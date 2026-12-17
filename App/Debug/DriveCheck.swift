#if DEBUG
import AppKit
import Foundation
import PosternCompose
import PosternCore
import PosternModel
import PosternServer

/// `Postern --drive-check` tries the Drive folder code against the real sandboxed reader, in a folder it makes in
/// Downloads and removes at the end. It needs neither Bridge nor a chosen folder, and touches nothing else.
enum DriveCheck {
    static func run() async -> Int32 {
        let base = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Downloads/\(PosternVariant.appName)/Drive check \(UUID().uuidString.prefix(8))")
        var failures = 0
        func check(_ ok: Bool, _ what: String) {
            SelfTest.say((ok ? "PASS " : "FAIL ") + what)
            if !ok { failures += 1 }
        }
        do {
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: base) }
            let drive = DriveFolder(root: base, reader: ParserClient())

            _ = try drive.createFolder("Factures/2026")
            let note = try drive.write(Data("Bonjour, ceci est un essai de Postern.".utf8), to: "Factures/2026/note.txt", numbered: true)
            check(note.path == "Factures/2026/note.txt", "writes a new file")
            let second = try drive.write(Data("deux".utf8), to: "Factures/2026/note.txt", numbered: true)
            check(second.path == "Factures/2026/note 2.txt", "gives a taken name a number")
            check((try? drive.write(Data("x".utf8), to: "Factures/2026/note.txt", numbered: false)) == nil, "never replaces a file")
            check((try? drive.write(Data("x".utf8), to: "run.command", numbered: true)) == nil, "refuses a script")

            let (_, text) = try await drive.read("Factures/2026/note.txt", maxChars: 2000)
            check(text.text.contains("essai de Postern"), "reads a text file through the sandboxed reader")

            _ = try drive.write(Self.pdf("Facture 42, total 12.50"), to: "Factures/2026/facture.pdf", numbered: true)
            let (_, pdf) = try await drive.read("Factures/2026/facture.pdf", maxChars: 2000)
            check(pdf.kind == .pdf && pdf.text.contains("Facture 42"), "reads a PDF through the sandboxed reader")

            _ = try drive.write(Data("Date;Montant\n2026-12-01;12.50\n".utf8), to: "liste.csv", numbered: true)
            let (_, csv) = try await drive.read("liste.csv", maxChars: 2000)
            check(csv.text.contains("2026-12-01"), "reads a CSV")

            let found = try drive.search(DriveQuery(name: "FACTURE", extensions: ["pdf"]), limit: 10).items.map(\.path)
            check(found == ["Factures/2026/facture.pdf"], "searches by name and type")

            let moved = try drive.move("liste.csv", toFolder: "Factures", newName: "liste 2026.csv")
            check(moved.path == "Factures/liste 2026.csv", "moves and renames")

            let outside = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
            try FileManager.default.createSymbolicLink(at: base.appendingPathComponent("Lien"), withDestinationURL: outside)
            check((try? drive.list("Lien", depth: 1, limit: 10)) == nil, "does not follow a link out of the folder")
            check((try? drive.entries(["../x"])) == nil, "refuses ..")

            let listed = Set(try drive.list("", depth: 5, limit: 100).items.map(\.path))
            check(listed == ["Factures", "Factures/2026", "Factures/2026/facture.pdf", "Factures/2026/note 2.txt",
                             "Factures/2026/note.txt", "Factures/liste 2026.csv"], "lists the folder, links left out")

            let attached = try await drive.attachment("Factures/2026/facture.pdf")
            check(attached.filename == "facture.pdf" && attached.mimeType == "application/pdf", "attaches a file as it is")

            // Downloads › Postern and its outbox: what the check puts there, it removes.
            let exported = try await drive.export("Factures/2026/facture.pdf")
            defer { try? FileManager.default.removeItem(atPath: exported.path) }
            let marked = try? URL(fileURLWithPath: exported.path).resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
            check(FileManager.default.fileExists(atPath: exported.path) && marked != nil, "copies a file to Downloads, marked as downloaded")
            let outboxName = "Drive check \(UUID().uuidString.prefix(8)).txt"
            let outboxFile = PosternFolders.outbox.appendingPathComponent(outboxName)
            try Data("depuis l'outbox".utf8).write(to: outboxFile)
            defer { try? FileManager.default.removeItem(at: outboxFile) }
            let imported = try drive.importFromOutbox(outboxName, toFolder: "Factures")
            check(imported.path == "Factures/\(outboxName)", "copies an outbox file into the folder")

            check(DriveAccess.isSynced(URL(fileURLWithPath: "/Users/a/Library/CloudStorage/ProtonDrive-a@proton.me-folder/Docs")),
                  "knows Proton Drive's folder")
            check(DriveAccess.isSynced(URL(fileURLWithPath: "/Users/a/Library/CloudStorage/Proton Drive")), "knows it with a space")
            check(!DriveAccess.isSynced(URL(fileURLWithPath: "/Users/a/Library/CloudStorage/GoogleDrive-a@gmail.com")), "not another drive")
            check(!DriveAccess.isSynced(URL(fileURLWithPath: "/Users/a/Documents/ProtonDrive")), "not a folder elsewhere")
        } catch {
            check(false, "unexpected error: \(error)")
        }
        SelfTest.say(failures == 0 ? "Drive check passed." : "Drive check: \(failures) failure(s).")
        return failures == 0 ? 0 : 1
    }

    /// A one-page PDF holding this text, drawn by Core Graphics.
    static func pdf(_ text: String) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        context.beginPDFPage(nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: CTFontCreateWithName("Helvetica" as CFString, 18, nil),
        ]))
        context.textPosition = CGPoint(x: 72, y: 760)
        CTLineDraw(line, context)
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }
}
#endif

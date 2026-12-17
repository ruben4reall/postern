#if os(macOS)
import Foundation
import Testing
import PosternMail
import PosternModel
@testable import PosternCore
import PosternServer

/// The reader of the tests: the same code as Postern's sandboxed reader, in this process.
struct InProcessReader: MessageReading {
    func sanitize(_ raw: Data, maxChars: Int) async throws -> SanitizedMessage {
        try MessageSanitizer.sanitize(raw: raw, maxChars: maxChars)
    }

    func attachment(_ raw: Data, index: Int) async throws -> (data: Data, filename: String?, mimeType: String) {
        let file = try MessageSanitizer.attachment(raw: raw, index: index)
        return (file.data, file.filename, file.mimeType)
    }

    func readAttachment(_ raw: Data, index: Int, maxChars: Int) async throws -> AttachmentContent {
        try MessageSanitizer.readAttachment(raw: raw, index: index, maxChars: maxChars)
    }
}

/// The shared Drive folder on disk: a temporary folder stands in for the one Proton Drive's app keeps in sync.
@Suite struct DriveFolderTests {
    /// A shared folder, and a folder beside it that Postern must never reach.
    func folders() throws -> (root: URL, outside: URL, drive: DriveFolder) {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("postern-drive-\(UUID().uuidString)")
        let root = base.appendingPathComponent("Proton Drive")
        let outside = base.appendingPathComponent("Private")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: outside, withIntermediateDirectories: true)
        try Data("secret".utf8).write(to: outside.appendingPathComponent("secret.txt"))
        return (root, outside, DriveFolder(root: root, reader: InProcessReader()))
    }

    func cleanUp(_ root: URL) { try? FileManager.default.removeItem(at: root.deletingLastPathComponent()) }

    @Test func aPathNeverLeavesTheSharedFolder() throws {
        for path in ["../Private/secret.txt", "a/../../b", ".ssh/id", "a//b", "a/./b", "Invoices/.hidden"] {
            #expect(throws: PosternError.self, "\(path)") { try DriveFolder.parts(path) }
        }
        #expect(try DriveFolder.parts("/Invoices/2026/") == ["Invoices", "2026"])
        #expect(try DriveFolder.parts("") == [])
    }

    @Test func aLinkIsNeverFollowed() async throws {
        let (root, outside, drive) = try folders()
        defer { cleanUp(root) }
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("Link"), withDestinationURL: outside)
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent("file.txt"),
                                                   withDestinationURL: outside.appendingPathComponent("secret.txt"))
        #expect(try drive.list("", depth: 3, limit: 100).items.isEmpty)
        #expect(try drive.search(DriveQuery(name: "secret"), limit: 10).items.isEmpty)
        await #expect(throws: PosternError.self) { _ = try await drive.read("Link/secret.txt", maxChars: 1000) }
        await #expect(throws: PosternError.self) { _ = try await drive.read("file.txt", maxChars: 1000) }
        #expect(throws: PosternError.self) { _ = try drive.write(Data("x".utf8), to: "Link/new.txt", numbered: true) }
        #expect(throws: PosternError.self) { _ = try drive.createFolder("Link/Inside") }
        #expect(throws: PosternError.self) { _ = try drive.move("Link", toFolder: nil, newName: "Other") }
        #expect(try FileManager.default.contentsOfDirectory(atPath: outside.path) == ["secret.txt"])
    }

    @Test func aFileIsNeverReplaced() throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        _ = try drive.createFolder("Notes")
        #expect(try drive.write(Data("one".utf8), to: "Notes/a.txt", numbered: true).path == "Notes/a.txt")
        #expect(try drive.write(Data("two".utf8), to: "Notes/a.txt", numbered: true).path == "Notes/a 2.txt")
        #expect(throws: PosternError.self) { _ = try drive.write(Data("three".utf8), to: "Notes/a.txt", numbered: false) }
        #expect(try Data(contentsOf: root.appendingPathComponent("Notes/a.txt")) == Data("one".utf8))
        _ = try drive.write(Data("b".utf8), to: "b.txt", numbered: true)
        #expect(throws: PosternError.self) { _ = try drive.move("b.txt", toFolder: "Notes", newName: "a.txt") }
        #expect(throws: PosternError.self) { _ = try drive.write(Data("x".utf8), to: "Missing/c.txt", numbered: true) }
    }

    @Test func programsAreNeitherWrittenNorNamed() throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        for name in ["run.command", "Setup.app", "script.SH", "page.webloc"] {
            #expect(throws: PosternError.self, "\(name)") { _ = try drive.write(Data("x".utf8), to: name, numbered: true) }
        }
        _ = try drive.write(Data("x".utf8), to: "notes.txt", numbered: true)
        #expect(throws: PosternError.self) { _ = try drive.move("notes.txt", toFolder: nil, newName: "notes.command") }
        #expect(throws: PosternError.self) { _ = try drive.write(Data(count: DriveFolder.maxWriteBytes + 1), to: "big.bin", numbered: true) }
    }

    @Test func aFileIsReadByTheReaderAsAnAttachment() async throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        _ = try drive.createFolder("Invoices/2026")
        _ = try drive.write(Data("Date;Amount\n2026-12-01;12.50\n".utf8), to: "Invoices/2026/list.csv", numbered: true)
        let (entry, content) = try await drive.read("Invoices/2026/list.csv", maxChars: 1000)
        #expect(entry.path == "Invoices/2026/list.csv" && content.filename == "list.csv")
        #expect(content.text.contains("2026-12-01") && content.kind == .text)
        await #expect(throws: PosternError.self) { _ = try await drive.read("Invoices", maxChars: 1000) }
    }

    @Test func searchFindsNamesWithoutCaseOrAccentsNewestFirst() throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        _ = try drive.createFolder("Factures")
        let old = try drive.write(Data("a".utf8), to: "Factures/Été 2025.pdf", numbered: true)
        let new = try drive.write(Data("b".utf8), to: "Factures/ete 2026.pdf", numbered: true)
        _ = try drive.write(Data("c".utf8), to: "ete.txt", numbered: true)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_700_000_000)],
                                              ofItemAtPath: root.appendingPathComponent(old.path).path)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_800_000_000)],
                                              ofItemAtPath: root.appendingPathComponent(new.path).path)
        let pdfs = try drive.search(DriveQuery(name: "ÉTÉ", extensions: ["PDF"]), limit: 10).items.map(\.path)
        #expect(pdfs == ["Factures/ete 2026.pdf", "Factures/Été 2025.pdf"])
        let recent = try drive.search(DriveQuery(name: "ete", modifiedSince: Date(timeIntervalSince1970: 1_750_000_000)), limit: 10)
        #expect(!recent.items.map(\.path).contains("Factures/Été 2025.pdf"))
        #expect(try drive.search(DriveQuery(name: "ete"), limit: 1).truncated)
    }

    @Test func listingKeepsToItsDepthAndSkipsHiddenFiles() throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        _ = try drive.createFolder("A/B/C")
        _ = try drive.write(Data("x".utf8), to: "A/B/C/deep.txt", numbered: true)
        try Data("x".utf8).write(to: root.appendingPathComponent(".DS_Store"))
        #expect(try drive.list("", depth: 1, limit: 100).items.map(\.path) == ["A"])
        #expect(try drive.list("", depth: 2, limit: 100).items.map(\.path) == ["A", "A/B"])
        #expect(try drive.list("A", depth: 5, limit: 100).items.map(\.path) == ["A/B", "A/B/C", "A/B/C/deep.txt"])
        let cut = try drive.list("", depth: 5, limit: 2)
        #expect(cut.items.count == 2 && cut.truncated)
    }

    @Test func anAttachmentCarriesTheFileAsItIs() async throws {
        let (root, outside, drive) = try folders()
        defer { cleanUp(root) }
        let bytes = Data((0..<3000).map { UInt8($0 % 251) })
        try bytes.write(to: root.appendingPathComponent("scan.pdf"))
        let file = try await drive.attachment("scan.pdf")
        #expect(file.filename == "scan.pdf" && file.data == bytes && file.mimeType == "application/pdf")
        // A hard link to a file outside the folder is a file with two names: neither attached nor read.
        try FileManager.default.linkItem(at: outside.appendingPathComponent("secret.txt"), to: root.appendingPathComponent("copy.txt"))
        await #expect(throws: PosternError.self) { _ = try await drive.attachment("copy.txt") }
        await #expect(throws: PosternError.self) { _ = try await drive.read("copy.txt", maxChars: 1000) }
        await #expect(throws: PosternError.self) { _ = try await drive.attachment("missing.pdf") }
        try FileManager.default.createDirectory(at: root.appendingPathComponent("Folder"), withIntermediateDirectories: true)
        await #expect(throws: PosternError.self) { _ = try await drive.attachment("Folder") }
    }

    @Test func aFolderCannotMoveInsideItself() throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        _ = try drive.createFolder("A/B")
        #expect(throws: PosternError.self) { _ = try drive.move("A", toFolder: "A/B", newName: nil) }
        #expect(try drive.move("A/B", toFolder: "", newName: "Moved").path == "Moved")
        #expect(throws: PosternError.self) { _ = try drive.move("", toFolder: "A", newName: nil) }
    }

    @Test func onlyWhatIsThereCanBeOfferedForTheTrash() throws {
        let (root, _, drive) = try folders()
        defer { cleanUp(root) }
        _ = try drive.write(Data("x".utf8), to: "a.txt", numbered: true)
        #expect(try drive.entries(["a.txt"]).map(\.path) == ["a.txt"])
        #expect(throws: PosternError.self) { _ = try drive.entries(["gone.txt"]) }
        #expect(throws: PosternError.self) { _ = try drive.entries([""]) }
    }
}
extension FoldersTests {
    /// Downloads and a shared Drive folder, both temporary; in this suite, so no other test moves Downloads meanwhile.
    func withDownloadsAndDrive(_ body: (URL, URL, DriveFolder) async throws -> Void) async throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("postern-copy-\(UUID().uuidString)")
        let downloads = base.appendingPathComponent("Downloads")
        let root = base.appendingPathComponent("Proton Drive")
        try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        PosternFolders.downloadsOverride = downloads
        defer {
            PosternFolders.downloadsOverride = nil
            try? FileManager.default.removeItem(at: base)
        }
        PosternFolders.prepare()
        try await body(downloads, root, DriveFolder(root: root, reader: InProcessReader()))
    }

    @Test func aDriveFileIsCopiedToDownloadsMarkedAsDownloaded() async throws {
        try await withDownloadsAndDrive { _, root, drive in
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Factures"), withIntermediateDirectories: true)
            try Data("facture".utf8).write(to: root.appendingPathComponent("Factures/a.pdf"))
            let first = try await drive.export("Factures/a.pdf")
            let second = try await drive.export("Factures/a.pdf")
            #expect(first.path == PosternFolders.saved.appendingPathComponent("a.pdf").path)
            #expect(second.filename == "a 2.pdf")
            #expect(try Data(contentsOf: URL(fileURLWithPath: first.path)) == Data("facture".utf8))
            let quarantine = try URL(fileURLWithPath: first.path).resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties
            #expect(quarantine != nil)
            try Data("echo hi".utf8).write(to: root.appendingPathComponent("run.command"))
            await #expect(throws: PosternError.self) { _ = try await drive.export("run.command") }
        }
    }

    @Test func anOutboxFileIsCopiedIntoTheDriveWithoutReplacingAnything() async throws {
        try await withDownloadsAndDrive { _, root, drive in
            try FileManager.default.createDirectory(at: root.appendingPathComponent("Candidatures"), withIntermediateDirectories: true)
            try Data("cv".utf8).write(to: PosternFolders.outbox.appendingPathComponent("CV.pdf"))
            let first = try drive.importFromOutbox("CV.pdf", toFolder: "Candidatures")
            let second = try drive.importFromOutbox("CV.pdf", toFolder: "Candidatures")
            #expect(first.path == "Candidatures/CV.pdf" && second.path == "Candidatures/CV 2.pdf")
            #expect(try Data(contentsOf: root.appendingPathComponent("Candidatures/CV.pdf")) == Data("cv".utf8))
            try Data("echo hi".utf8).write(to: PosternFolders.outbox.appendingPathComponent("run.command"))
            #expect(throws: PosternError.self) { _ = try drive.importFromOutbox("run.command", toFolder: "") }
            #expect(throws: PosternError.self) { _ = try drive.importFromOutbox("../secret.txt", toFolder: "") }
            #expect(throws: PosternError.self) { _ = try drive.importFromOutbox("CV.pdf", toFolder: "Missing") }
        }
    }
}
#endif

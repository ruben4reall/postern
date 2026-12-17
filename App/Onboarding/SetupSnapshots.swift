#if DEBUG
import AppKit
import PosternApproval
import PosternAudit
import PosternCompose
import PosternBridge
import PosternCore
import PosternClients
import PosternModel
import PosternPolicy
import SwiftUI

/// Renders each setup step in a window that is never put on screen. The sandbox keeps the app out of the rest of
/// the disk, so the images go to stdout as `name<TAB>base64` lines.
@MainActor
enum SetupSnapshots {
    static func write() {
        _ = NSApplication.shared
        writeSetup()
    }

    private static func render(_ root: some View, size: NSSize, appearance: NSAppearance.Name, name: String) {
        let view = NSHostingView(rootView: root.background(Color(nsColor: .windowBackgroundColor)))
        view.frame = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.appearance = NSAppearance(named: appearance)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let png = bitmap.representation(using: .png, properties: [:]) {
            print("\(name)\t\(png.base64EncodedString())")
        }
    }

    /// Puts the real control window outside every display, prints its window number, and keeps it there for the
    /// given time so `screencapture -l` can take it. Nothing appears on screen and focus is not taken.
    static func holdControlWindow(pane: String, dark: Bool, seconds: Double, height: CGFloat = 640) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let model = sampleModel(pane: ControlModel.Pane(rawValue: pane) ?? .overview)
        if pane == "welcome" { model.configured = false }
        if seconds < 0 {
            let view = NSHostingView(rootView: ControlSnapshot(model: model).frame(width: 940, height: height))
            view.frame = NSRect(x: 0, y: 0, width: 940, height: height)
            let flat = NSWindow(contentRect: view.frame, styleMask: [.borderless], backing: .buffered, defer: false)
            flat.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            flat.contentView = view
            flat.setFrameOrigin(NSPoint(x: -6000, y: -6000))
            flat.orderFrontRegardless()
            return printImage(of: flat, name: "control-\(pane)-\(dark ? "dark" : "light").png")
        }
        let host = NSHostingController(rootView: ControlView(model: model))
        host.sceneBridgingOptions = [.toolbars, .title]
        let window = NSWindow(contentViewController: host)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.toolbarStyle = .unified
        window.title = "Postern"
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setContentSize(NSSize(width: 940, height: 640))
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        window.orderFrontRegardless()
        if seconds < 0 { return printImage(of: window, name: "control-\(pane)-\(dark ? "dark" : "light").png") }
        print(window.windowNumber)
        fflush(stdout)
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// Draws a window that is off screen into a PNG on stdout, `name<TAB>base64`: no screen recording needed.
    static func printImage(of window: NSWindow, name: String) {
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        guard let view = window.contentView?.superview ?? window.contentView,
              let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let png = bitmap.representation(using: .png, properties: [:]) {
            print("\(name)\t\(png.base64EncodedString())")
            fflush(stdout)
        }
    }

    /// The approval panel with a sample reply, kept outside every display for `screencapture -l`.
    static func holdApprovalPanel(dark: Bool, kind: String, seconds: Double) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let rootView: AnyView
        let title: String
        switch kind {
        case "trash", "erase":
            let erase = kind == "erase"
            let items = [
                DeletionItem(id: MessageID(mailbox: "INBOX", uidValidity: 1, uid: 4120), mailbox: erase ? "Trash" : "INBOX",
                             from: "Weekly Digest <news@digest.example>", subject: "Your week in review",
                             date: Date(timeIntervalSince1970: 1_792_051_200)),
                DeletionItem(id: MessageID(mailbox: "INBOX", uidValidity: 1, uid: 4121), mailbox: erase ? "Spam" : "INBOX",
                             from: "Flash Sale <deals@shop.example>", subject: "48 hours only: 30% off",
                             date: Date(timeIntervalSince1970: 1_792_137_600)),
                DeletionItem(id: MessageID(mailbox: "Archive", uidValidity: 1, uid: 88), mailbox: erase ? "Trash" : "Archive",
                             from: "noreply@tickets.example", subject: "Your receipt", date: Date(timeIntervalSince1970: 1_791_878_400)),
            ]
            let request = DeletionRequest(tool: kind == "erase" ? "delete_permanently" : "trash_messages",
                                          client: "Claude Code", items: items, permanent: kind == "erase")
            rootView = AnyView(DeletionView(request: request, deadline: Date().addingTimeInterval(97)) { _ in })
            title = kind == "erase" ? String(localized: "Approve Erasing") : String(localized: "Approve Trash")
        case "drive":
            let items = [
                FileItem(path: "Factures/2025/Swisscom novembre.pdf", isFolder: false, size: 184_320, modified: Date(timeIntervalSince1970: 1_792_051_200)),
                FileItem(path: "Factures/2025/Swisscom novembre 2.pdf", isFolder: false, size: 184_320, modified: Date(timeIntervalSince1970: 1_792_137_600)),
                FileItem(path: "Brouillons anciens", isFolder: true, size: nil, modified: Date(timeIntervalSince1970: 1_791_878_400)),
            ]
            let request = FileDeletionRequest(tool: "drive_trash_files", client: "Claude Code", folder: "Documents", items: items)
            rootView = AnyView(FileDeletionView(request: request, deadline: Date().addingTimeInterval(97)) { _ in })
            title = String(localized: "Approve Trash")
        case "batch":
            let messages = (0..<6).map { index -> OutgoingMessage in
                let companies = ["Acme", "Globex", "Initech", "Umbrella", "Hooli", "Stark"]
                let letter = try! OutgoingAttachment.make(filename: "Lettre-\(companies[index]).pdf", data: samplePDF())
                let cv = try! OutgoingAttachment.make(filename: "CV.pdf", data: samplePDF())
                return try! OutgoingMessage.make(
                    from: Address(name: "Ruben", email: "ruben@pm.me"),
                    to: [Address(name: "Ressources humaines", email: "rh@\(companies[index].lowercased()).example")],
                    subject: "Candidature : vendeur chez \(companies[index])",
                    body: "Madame, Monsieur,\n\nJe vous adresse ma candidature pour le poste de vendeur chez \(companies[index]). Vous trouverez ci-joint mon CV et ma lettre.",
                    attachments: [cv, letter]
                )
            }
            let items = messages.enumerated().map { index, message in
                BatchItem(message: message, badges: [message.envelopeRecipients[0]: index == 2 ? [.firstContact] : []], context: nil)
            }
            let request = BatchApprovalRequest(
                tool: "send_drafts", client: "Claude Code", items: items,
                schedule: BatchSchedule(start: nil, spacing: 30, sendsPerHour: 100, sendsPerDay: 1000, finish: Date().addingTimeInterval(180))
            )
            rootView = AnyView(BatchApprovalView(request: request, deadline: Date().addingTimeInterval(840), send: { _ in }, reject: { _ in }))
            title = String(localized: "Approve \(6) Emails")
        default:
            rootView = AnyView(ApprovalView(request: sampleApproval(attachments: kind == "attachments"),
                                            deadline: Date().addingTimeInterval(97)) { _ in })
            title = String(localized: "Approve Email")
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: rootView))
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.title = title
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        window.orderFrontRegardless()
        if seconds < 0 { return printImage(of: window, name: "approval-\(kind)-\(dark ? "dark" : "light").png") }
        print(window.windowNumber)
        fflush(stdout)
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    static func sampleApproval(attachments: Bool) -> ApprovalRequest {
        let files = attachments ? [
            try! OutgoingAttachment.make(filename: "Invoice September.pdf", data: samplePDF()),
            try! OutgoingAttachment.make(filename: "Site photo.png", data: SelfTestRun.png()),
        ] : []
        let message = try! OutgoingMessage.make(
            from: Address(name: nil, email: "ruben@example.ch"),
            to: [Address(name: "Billing", email: "billing@pay-studio.example")],
            cc: [Address(name: nil, email: "team@studio.example")],
            subject: "Re: Invoice for September",
            body: "Hello Anna,\n\nThanks for the invoice. The transfer will leave on Monday.\n\nBest,\nRuben",
            quoted: "On Fri 17 Oct 2026, Anna Keller <anna@studio.example> wrote:\n> Please find the invoice attached.\n> Payment details changed, use the new account below.",
            inReplyTo: "<abc@studio.example>", attachments: files
        )
        return ApprovalRequest(
            tool: "reply_to_message", client: "Claude Code", message: message,
            badges: ["billing@pay-studio.example": [.replyToDiffers, .firstContact, .cameFromEmail], "team@studio.example": []],
            context: "Reply to Anna Keller <anna@studio.example>: Invoice for September"
        )
    }

    static func samplePDF() -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 420, height: 595)
        guard let consumer = CGDataConsumer(data: data), let context = CGContext(consumer: consumer, mediaBox: &box, nil) else { return Data() }
        context.beginPDFPage(nil)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(box)
        context.setFillColor(gray: 0.15, alpha: 1)
        for line in 0..<14 { context.fill(CGRect(x: 40, y: 520 - line * 30, width: line % 4 == 3 ? 180 : 340, height: 9)) }
        context.endPDFPage()
        context.closePDF()
        return data as Data
    }

    static func sampleModel(pane: ControlModel.Pane) -> ControlModel {
        let pin = CertificatePin(sha256Hex: "7F2193528AB83E4142D113FCB7C8623A64EB7066AFBBC3650BF1F1A010547168")
        let home = ClientConnector.realHome
        do {
            do {
                let model = ControlModel(live: false)
                model.pane = pane
                model.configured = true
                model.policy = Policy(enabledTools: ToolPreset.assistant.tools,
                                      hiddenMailboxes: ["Folders/Health"], pauseWhenLocked: true,
                                      trustedRecipients: ["ruben@example.ch"], sendsPerHour: 20, sendsPerDay: 100)
                model.connectedApps = ["Claude Code", "Claude Code", "Codex"]
                model.driveFolder = ClientConnector.realHome.appendingPathComponent("Library/CloudStorage/ProtonDrive-ruben@example.ch-folder/Documents")
                model.pin = pin
                model.endpoint = BridgeEndpoint(imap: BridgePort(port: 1143, mode: .startTLS), smtp: BridgePort(port: 1025, mode: .implicit))
                // A debug build never starts Sparkle: the section shows, its controls stay off.
                if pane == .security { model.updates = Updates() }
                model.mailboxState = .loaded
                model.mailboxes = [
                    MailboxInfo(name: "INBOX", kind: .system, total: 140, unread: 12),
                    MailboxInfo(name: "Archive", kind: .system, total: 1052, unread: 0),
                    MailboxInfo(name: "Sent", kind: .system, total: 627, unread: 0),
                    MailboxInfo(name: "All Mail", kind: .virtual, total: 3563, unread: 12),
                    MailboxInfo(name: "Folders/Health", kind: .folder, total: 31, unread: 0),
                    MailboxInfo(name: "Folders/Invoices", kind: .folder, total: 69, unread: 2),
                    MailboxInfo(name: "Folders/Travel", kind: .folder, total: 18, unread: 0),
                    MailboxInfo(name: "Labels/To pay", kind: .label, total: 4, unread: 1),
                ]
                model.clients = [
                    ClientRow(target: ClientTarget(id: "a", title: "Claude Code", kind: .claudeCode, fileURL: home.appendingPathComponent(".claude.json"), bookmark: nil), installed: true, status: .connected),
                    ClientRow(target: ClientTarget(id: "b", title: "Claude Desktop", kind: .claudeDesktop, fileURL: home.appendingPathComponent(ClientKind.claudeDesktop.relativePath), bookmark: nil), installed: true, status: .notConnected),
                    ClientRow(target: ClientTarget(id: "c", title: "Codex", kind: .codex, fileURL: home.appendingPathComponent(".codex/config.toml"), bookmark: nil), installed: true, status: .connected),
                    ClientRow(target: ClientTarget(id: "d", title: "Cursor", kind: .cursor, fileURL: home.appendingPathComponent(".cursor/mcp.json"), bookmark: nil), installed: true, status: .notConnected),
                    ClientRow(target: ClientTarget(id: "e", title: "VS Code (Copilot)", kind: .vscode, fileURL: home.appendingPathComponent(ClientKind.vscode.relativePath), bookmark: nil), installed: true, status: .notConnected),
                    ClientRow(target: ClientTarget(id: "f", title: "Gemini CLI", kind: .geminiCLI, fileURL: home.appendingPathComponent(".gemini/settings.json"), bookmark: nil), installed: false, status: .notConnected),
                ]
                let now = Date()
                model.activity = [
                    ActivityRecord(date: now.addingTimeInterval(-40), client: "Claude Code", tool: "get_message", outcome: "ok", items: 1, previous: ""),
                    ActivityRecord(date: now.addingTimeInterval(-55), client: "Claude Code", tool: "search_messages", outcome: "ok", items: 8, previous: ""),
                    ActivityRecord(date: now.addingTimeInterval(-300), client: "Codex", tool: "get_thread", outcome: "policy_disabled", items: nil, previous: ""),
                    ActivityRecord(date: now.addingTimeInterval(-900), client: "Claude Code", tool: "search_messages", outcome: "scope_hidden", items: nil, previous: ""),
                    ActivityRecord(date: now.addingTimeInterval(-3600), client: "Claude Code", tool: "list_mailboxes", outcome: "ok", items: 30, previous: ""),
                ]
                // Two weeks of calls for the chart, a few refused.
                for day in 1..<14 {
                    for call in 0..<((day * 7) % 11 + 3) {
                        model.activity.append(ActivityRecord(date: now.addingTimeInterval(-Double(day) * 86_400 - Double(call) * 600), client: "Claude Code",
                                                             tool: call % 4 == 0 ? "get_messages" : "search_messages", outcome: call % 9 == 5 ? "policy_disabled" : "ok",
                                                             items: 5, previous: ""))
                    }
                }
                model.recentSends = (0..<14).map { now.addingTimeInterval(-Double($0) * 4000) }
                model.protonLimitHits = pane == .security ? [ProtonLimitLog.Hit(date: now.addingTimeInterval(-86_400 * 3), sentInLastDay: 212)] : []
                model.integrity = .intact(count: 128)
                return model
            }
        }
    }

    private static func writeSetup() {
        let pin = CertificatePin(sha256Hex: "7F2193528AB83E4142D113FCB7C8623A64EB7066AFBBC3650BF1F1A010547168")
        for appearance in [NSAppearance.Name.aqua, .darkAqua] {
            for step in OnboardingModel.Step.allCases {
                let model = OnboardingModel {}
                model.step = step
                model.bridgeVersion = "03.27.01"
                model.imap = PortIdentity(mode: .startTLS, greeting: "", pin: pin)
                if step == .signIn { model.username = "ruben@example.ch" }
                let view = NSHostingView(rootView: OnboardingView(model: model).background(Color(nsColor: .windowBackgroundColor)))
                view.frame = NSRect(x: 0, y: 0, width: 540, height: 500)
                let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .fullSizeContentView],
                                      backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.appearance = NSAppearance(named: appearance)
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                let name = "\(step.rawValue + 1)-\(step)-\(appearance == .aqua ? "light" : "dark").png"
                if let png = bitmap.representation(using: .png, properties: [:]) {
                    print("\(name)\t\(png.base64EncodedString())")
                }
            }
        }
    }
}
#endif

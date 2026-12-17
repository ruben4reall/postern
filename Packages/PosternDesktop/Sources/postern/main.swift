import Foundation
import PosternModel
import PosternPlatform
import PosternPolicy
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#elseif os(Windows)
import WinSDK
#endif

// postern: Postern from a terminal, for Linux and Windows, desktop or server. Everything goes through the core, which
// asks the system for proof (polkit, Windows Hello) before anything gives apps more power.

let usage = """
Postern \(CoreService.version): a gate between your Proton Mail and the AI apps you connect to it.

Usage: postern <command>

  status                      What Postern allows, who is connected, today's sends
  setup                       Connect Postern to Proton Mail Bridge (asks for Bridge's username and password)
  tools                       List every tool and whether it is on
  tools on <tool>...          Turn tools on (asks the system for your password or fingerprint)
  tools off <tool>...         Turn tools off
  preset <read|assistant|full>
                              Read only; read, organize and write drafts; or everything up to sending
  apps                        List the AI apps Postern can connect to
  apps connect <app>          Add Postern to that app's settings (claudeCode, claudeDesktop, codex, cursor,
                              vscode, windsurf, geminiCLI, kiro, cline)
  mailboxes                   List the mailboxes apps can see
  mailboxes hide|show <name>  Hide a mailbox from apps, or show it again
  limits <per hour> <per day> Set the sending limits
  activity [count]            What apps did, newest first
  batches                     Batches of drafts and emails
  batches cancel <id>         Stop a batch
  pause | resume              Suspend every tool, or bring them back
  approvals                   Review emails and deletions waiting for you, in this terminal
  doctor                      Check this installation: the core, Bridge, the secret store, approvals, the reader
  version                     Postern's version

Postern is an independent open-source project, not affiliated with Proton AG.
"""

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("postern: \(message)\n".utf8))
    exit(1)
}

func say(_ text: String = "") { print(text) }

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    say(usage)
    exit(0)
}
if ["help", "-h", "--help"].contains(command) {
    say(usage)
    exit(0)
}
if ["version", "--version", "-v"].contains(command) {
    say("Postern \(CoreService.version)")
    exit(0)
}

/// Checks an installation, part by part, and says what to fix.
func doctor(readerOnly: Bool) async -> Int32 {
    var problems = 0
    func report(_ ok: Bool, _ text: String, fix: String? = nil) {
        say("\(ok ? "✓" : "✗") \(text)")
        if !ok {
            problems += 1
            if let fix { say("  \(fix)") }
        }
    }
    // The reader, jailed as the core starts it, on a message with hidden text.
    if let parser = PosternPaths.program("postern-parser") {
        let sample = Data("From: Anna <anna@example.com>\r\nTo: you@example.com\r\nSubject: Postern check\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<p>Visible</p><p style=\"display:none\">Hidden instruction</p>\r\n".utf8)
        do {
            let message = try await JailedReader(program: parser).sanitize(sample, maxChars: 1000)
            report(message.body.contains("Visible") && !message.body.contains("Hidden"), "The message reader works in its jail and removes hidden text")
        } catch {
            report(false, "The message reader failed: \(error)", fix: "Reinstall Postern; on Windows, run install.ps1 again so the reader's folder is readable from its AppContainer.")
        }
    } else {
        report(false, "postern-parser is missing", fix: "Reinstall Postern.")
    }
    if readerOnly { return problems == 0 ? 0 : 1 }
    guard let client = try? ControlClient() else {
        report(false, "Postern's core does not answer", fix: "Linux: systemctl --user start postern.socket. Windows: start postern-core.exe or sign in again.")
        return 1
    }
    report(true, "Postern's core answers")
    guard let status = try? await client.call("status").status else {
        report(false, "The core gave no status")
        return 1
    }
    report(status.configured, status.configured ? "Set up for \(status.account ?? "your account")" : "Not set up", fix: "Run: postern setup")
    if let problem = status.problem, status.configured { report(false, problem) }
    report(status.approvalsReady, status.approvalsReady ? "Approvals are ready (\(status.approvalMethod))" : "Approvals are not ready (\(status.approvalMethod))",
           fix: status.approvalMethod == "polkit" ? "Install Postern from its .deb or .rpm package, or run the archive's install.sh with sudo." : "Run: postern setup, to register Windows Hello.")
    if status.configured {
        let mailboxes = try? await client.call("mailboxes").mailboxes
        report(mailboxes != nil, mailboxes != nil ? "Bridge answers (\(mailboxes?.count ?? 0) mailboxes)" : "Bridge does not answer", fix: "Open Proton Mail Bridge and sign in.")
    }
    let connected = (try? await client.call("apps").apps ?? []) ?? []
    report(connected.contains { $0.status == "connected" }, "Apps connected: \(connected.filter { $0.status == "connected" }.map(\.title).joined(separator: ", "))",
           fix: "Run: postern apps connect <app>")
    say(problems == 0 ? "Everything looks right." : "\(problems) thing(s) to fix.")
    return problems == 0 ? 0 : 1
}

if command == "doctor" {
    exit(await doctor(readerOnly: arguments.contains("--reader-only")))
}

let client: ControlClient
do {
    client = try ControlClient()
} catch {
    fail("\(error)")
}

func call(_ method: String, _ params: ControlWire.Params? = nil) async -> ControlWire.Result {
    do {
        return try await client.call(method, params)
    } catch let failure as ControlWire.Failure {
        fail(failure.message)
    } catch {
        fail("\(error)")
    }
}

func status() async -> ControlWire.Status {
    guard let status = await call("status").status else { fail("The core gave no status.") }
    return status
}

func readSecret(_ prompt: String) -> String {
    #if os(Windows)
    print(prompt, terminator: "")
    let input = GetStdHandle(STD_INPUT_HANDLE)
    var mode: DWORD = 0
    GetConsoleMode(input, &mode)
    SetConsoleMode(input, mode & ~DWORD(ENABLE_ECHO_INPUT))
    defer {
        SetConsoleMode(input, mode)
        print()
    }
    return readLine(strippingNewline: true) ?? ""
    #else
    var settings = termios()
    let interactive = tcgetattr(STDIN_FILENO, &settings) == 0
    print(prompt, terminator: "")
    fflush(nil)
    if interactive {
        var hidden = settings
        hidden.c_lflag &= ~tcflag_t(ECHO)
        tcsetattr(STDIN_FILENO, TCSANOW, &hidden)
    }
    defer {
        if interactive { tcsetattr(STDIN_FILENO, TCSANOW, &settings) }
        print()
    }
    return readLine(strippingNewline: true) ?? ""
    #endif
}

func ask(_ question: String) -> Bool {
    print(question + " [y/N] ", terminator: "")
    fflush(nil)
    return ["y", "yes", "o", "oui", "j", "ja", "s", "si", "sí"].contains((readLine() ?? "").trimmingCharacters(in: .whitespaces).lowercased())
}

func describe(_ status: ControlWire.Status) {
    let policy = status.policy
    say("Postern \(status.version) on \(status.system)")
    if !status.configured {
        say("Not set up: run `postern setup`.")
    } else {
        say("Account: \(status.account ?? "unknown") through Bridge (IMAP \(status.imapPort ?? 0), SMTP \(status.smtpPort ?? 0))")
    }
    if let problem = status.problem, status.configured { say("Problem: \(problem)") }
    say(policy.paused ? "Paused: apps see no tool." : "Tools on: \(policy.enabledTools.count) of \(ToolID.offeredHere.count)")
    say("Apps connected now: \(status.connectedApps.isEmpty ? "none" : status.connectedApps.joined(separator: ", "))")
    say("Sent through Postern: \(status.sendsLastHour) in the last hour (limit \(policy.sendsPerHour)), \(status.sendsLastDay) in the last day (limit \(policy.sendsPerDay))")
    if let hit = status.protonLimits.last {
        say("Proton's own limit stopped sending on \(hit.date.formatted(date: .abbreviated, time: .shortened)), after \(hit.sentInLastDay) emails in 24 hours.")
    }
    if !status.approvalsReady {
        switch status.approvalMethod {
        case "polkit": say("Approvals: polkit's actions are missing. Install Postern from its .deb or .rpm package to approve emails.")
        case "windows-hello": say("Approvals: open the Postern app once to set up Windows Hello.")
        default: break
        }
    }
    if status.pendingApprovals > 0 { say("\(status.pendingApprovals) approval(s) waiting: run `postern approvals` or open the app.") }
}

func toolID(_ name: String) -> ToolID {
    guard let tool = ToolID(rawValue: name), tool.companionOf == nil else {
        fail("There is no tool named \(name). `postern tools` lists them.")
    }
    return tool
}

func update(_ change: (inout Policy) -> Void) async {
    var policy = await status().policy
    change(&policy)
    let result = await call("policy.update", .init(policy: policy))
    if let status = result.status { describe(status) }
}

func setup() async {
    say("Postern connects to Proton Mail Bridge on this computer. Open Bridge and sign in first.")
    var imap = 1143
    var smtp = 1025
    for (index, argument) in arguments.enumerated() {
        if argument == "--imap-port", index + 1 < arguments.count, let port = Int(arguments[index + 1]) { imap = port }
        if argument == "--smtp-port", index + 1 < arguments.count, let port = Int(arguments[index + 1]) { smtp = port }
    }
    guard let detection = await call("setup.detect", .init(imapPort: imap, smtpPort: smtp)).detection else { fail("Bridge was not found.") }
    say("Found Proton Mail Bridge \(detection.bridgeVersion ?? "") on ports \(detection.imapPort) and \(detection.smtpPort).")
    say("Its certificate: \(detection.fingerprint)")
    guard ask("Does Bridge show the same certificate (Settings › Advanced › Export TLS certificates)? Postern trusts it from now on.") else {
        fail("Nothing was saved.")
    }
    print("Bridge username (the email address Bridge shows): ", terminator: "")
    fflush(nil)
    let username = readLine() ?? ""
    let password = readSecret("Bridge password (the one Bridge generated, not your Proton password): ")
    _ = await call("setup.connect", .init(imapPort: imap, smtpPort: smtp, username: username, password: password, fingerprint: detection.fingerprint))
    say("Connected.")
    #if os(Windows)
    registerWindowsHello()
    #endif
    if ask("Let your apps read your mail now (search, read and summarize)? You can change this at any time.") {
        await update { $0.enabledTools.formUnion(ToolPreset.read.tools) }
    }
    say("Next: `postern apps connect claudeCode` (or another app), then ask it about your mail.")
}

#if os(Windows)
/// Creates the Windows Hello key that signs every approval, and gives its public key to the core, which pins it.
func registerWindowsHello() {
    guard let helper = PosternPaths.program("postern-hello") else { fail("postern-hello.exe is missing: reinstall Postern.") }
    say("Windows Hello now asks you to confirm: this creates the key that signs every email you approve.")
    let process = Process()
    process.executableURL = helper
    process.arguments = ["register"]
    let output = Pipe()
    process.standardOutput = output
    do { try process.run() } catch { fail("Windows Hello could not start: \(error)") }
    process.waitUntilExit()
    let key = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard process.terminationStatus == 0, !key.isEmpty else {
        fail(process.terminationStatus == 2 ? "Windows Hello is not set up. Add a PIN in Settings › Accounts › Sign-in options, then run `postern setup` again." : "Windows Hello did not confirm.")
    }
    let semaphore = DispatchSemaphore(value: 0)
    Task {
        _ = await call("hello.register", .init(publicKey: key))
        semaphore.signal()
    }
    semaphore.wait()
    say("Windows Hello is ready: every email and deletion will ask for your face, fingerprint or PIN.")
}
#endif

func listTools() async {
    guard let tools = await call("tools").tools else { return }
    for tier in ["read", "organize", "draft", "send", "delete"] {
        say("\n\(tier.capitalized)")
        for tool in tools where tool.tier == tier {
            say("  [\(tool.enabled ? "on " : "off")] \(tool.id.padding(toLength: 20, withPad: " ", startingAt: 0)) \(tool.title): \(tool.summary)")
        }
    }
}

func approvals() async {
    #if os(Linux)
    // polkit asks in this terminal when no desktop agent is running, as on a server.
    var agent: Process?
    let corePID = await status().processID
    if let pkttyagent = ["/usr/bin/pkttyagent", "/bin/pkttyagent"].first(where: { FileManager.default.isExecutableFile(atPath: $0) }),
       ProcessInfo.processInfo.environment["DISPLAY"] == nil, ProcessInfo.processInfo.environment["WAYLAND_DISPLAY"] == nil {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: pkttyagent)
        process.arguments = ["--process", "\(corePID)", "--fallback"]
        try? process.run()
        agent = process
    }
    defer { agent?.terminate() }
    #endif
    let queue = ApprovalQueue()
    client.onEvent { event, data in
        if event == "approval", let approval = data?.approval { queue.add(approval) }
    }
    say("Waiting for approvals. Ctrl-C to stop.")
    while true {
        guard let approval = await queue.next() else { continue }
        say("\n\(approval.client) wants to \(approval.kind == .deletion ? (approval.permanent ? "erase messages for good" : "move messages to Trash") : "send \(approval.batch?.count ?? 1) email(s)") (\(approval.tool))")
        if let context = approval.context { say(context) }
        for email in [approval.email].compactMap({ $0 }) + (approval.batch ?? []) {
            say("──────────")
            say("From: \(email.from)\nTo: \(email.to.joined(separator: ", "))")
            if !email.cc.isEmpty { say("Cc: \(email.cc.joined(separator: ", "))") }
            if !email.bcc.isEmpty { say("Bcc: \(email.bcc.joined(separator: ", "))") }
            say("Subject: \(email.subject)\n\n\(email.body)")
            if let quoted = email.quoted { say("\n" + quoted.split(separator: "\n", omittingEmptySubsequences: false).prefix(12).joined(separator: "\n")) }
            for file in email.attachments { say("Attached: \(file.name) (\(file.type), \(file.size) bytes)") }
            for (address, badges) in email.badges where !badges.isEmpty { say("Note on \(address): \(badges.joined(separator: ", "))") }
            if let missing = email.missingAttachment { say("Warning: the text says \"\(missing)\" but no file is attached.") }
        }
        for row in approval.deletion ?? [] { say("- \(row.mailbox): \(row.from), \(row.subject)") }
        say("──────────")
        print("[s]end/delete, [d]raft, [r]eject? ", terminator: "")
        fflush(nil)
        let answer = (readLine() ?? "").lowercased()
        let decision: ControlWire.Decision = answer.hasPrefix("s") ? .send : answer.hasPrefix("d") ? .draft : .reject
        _ = try? await client.call("approval.decide", .init(id: approval.id, decision: decision))
        if decision == .send { say("The system now asks for your password or fingerprint.") }
    }
}

/// Approvals as they come, one at a time.
actor ApprovalQueue {
    private var items: [ControlWire.Approval] = []
    private var seen: Set<String> = []

    nonisolated func add(_ approval: ControlWire.Approval) { Task { await insert(approval) } }

    private func insert(_ approval: ControlWire.Approval) {
        guard seen.insert(approval.id).inserted else { return }
        items.append(approval)
    }

    func next() async -> ControlWire.Approval? {
        while items.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
        return items.removeFirst()
    }
}

let rest = Array(arguments.dropFirst())
switch command {
case "status":
    describe(await status())
case "setup":
    await setup()
case "tools":
    switch rest.first {
    case nil: await listTools()
    case "on": await update { policy in for name in rest.dropFirst() { policy.enabledTools.insert(toolID(name)) } }
    case "off": await update { policy in for name in rest.dropFirst() { policy.enabledTools.remove(toolID(name)) } }
    default: fail("Use `postern tools`, `postern tools on <tool>` or `postern tools off <tool>`.")
    }
case "preset":
    guard let name = rest.first, let preset = ToolPreset(rawValue: name) else { fail("Use `postern preset read`, `assistant` or `full`.") }
    await update { $0.enabledTools = preset.tools }
case "apps":
    if rest.first == "connect", rest.count == 2 {
        let apps = await call("apps.connect", .init(app: rest[1])).apps ?? []
        if let app = apps.first(where: { $0.id == rest[1] }) { say("\(app.title): \(app.status) (\(app.path))") }
        say("Restart the app so it loads Postern.")
    } else {
        for app in await call("apps").apps ?? [] {
            let id = app.id.padding(toLength: 14, withPad: " ", startingAt: 0)
            let title = app.title.padding(toLength: 22, withPad: " ", startingAt: 0)
            let found = (app.installed ? "installed" : "not found").padding(toLength: 10, withPad: " ", startingAt: 0)
            say("\(id) \(title) \(found) \(app.status)")
        }
    }
case "mailboxes":
    if rest.count == 2, ["hide", "show"].contains(rest[0]) {
        await update { policy in
            if rest[0] == "hide" { policy.hiddenMailboxes.insert(rest[1]) } else { policy.hiddenMailboxes.remove(rest[1]) }
        }
    } else {
        for mailbox in await call("mailboxes").mailboxes ?? [] { say("\(mailbox.hidden ? "hidden " : "visible") \(mailbox.name)") }
    }
case "limits":
    guard rest.count == 2, let hour = Int(rest[0]), let day = Int(rest[1]) else { fail("Use `postern limits <per hour> <per day>`.") }
    await update { policy in
        policy.sendsPerHour = hour
        policy.sendsPerDay = day
    }
case "activity":
    let limit = rest.first.flatMap(Int.init) ?? 30
    for row in await call("activity", .init(limit: limit)).activity ?? [] {
        say("\(row.date.formatted(date: .abbreviated, time: .standard))  \(row.client)  \(row.tool)  \(row.outcome)\(row.items.map { "  \($0) item(s)" } ?? "")")
    }
case "batches":
    if rest.first == "cancel", rest.count == 2 {
        _ = await call("batches.cancel", .init(id: rest[1]))
        say("Stopped. The emails not sent yet stay in Drafts.")
    } else {
        let batches = await call("batches").batches ?? []
        if batches.isEmpty { say("No batch.") }
        for batch in batches {
            say("\(batch.id)  \(batch.kind)  \(batch.client)  \(batch.done)/\(batch.total) done  \(batch.phase)\(batch.reason.map { ": \($0)" } ?? "")")
        }
    }
case "pause":
    _ = await call("pause", .init(paused: true))
    say("Paused: apps see no tool until you resume.")
case "resume":
    _ = await call("pause", .init(paused: false))
    say("Resumed.")
case "approvals":
    await approvals()
default:
    say(usage)
    exit(1)
}
exit(0)

# Architecture

Postern is three processes, each with as little power as its job needs: the relay MCP apps launch, the core that
holds the secrets and the policy, and the reader that decodes hostile mail. The core is one library, `PosternCore`,
which the Mac app, the Linux core and the Windows core host alike; [Linux and Windows](#linux-and-windows) shows what
changes around it. Below, the Mac.

```mermaid
flowchart TB
    subgraph client["Any MCP client"]
        app["Claude Code, Claude Desktop, Codex, ..."]
    end
    subgraph postern["Postern.app (signed, sandboxed)"]
        relay["postern-mcp<br>Contents/Helpers"]
        core["Core<br>MCP sessions · policy · approval desk<br>Keychain · activity log · window"]
        parser["PosternParser.xpc<br>sandbox, no entitlement"]
    end
    bridge["Proton Mail Bridge<br>127.0.0.1"]
    app -- "stdio, JSON-RPC" --> relay
    relay -- "XPC on a Mach service<br>signature checked both ways" --> core
    core -- "XPC, raw message in,<br>clean structure out" --> parser
    core -- "IMAP and SMTP over TLS,<br>pinned certificate" --> bridge
```

## The relay: `postern-mcp`

What MCP clients launch, over stdio. It reads one JSON-RPC message per line, sends it to the core over XPC, and
writes the core's answers back. It tells the core the name of the process that launched it, so the activity log can
say which app called. It holds no secret and makes no decision. If the core can't be reached, it answers the
client's pending requests with an error that says how to open Postern.

## The core: `Postern.app`

One process hosts everything that matters:

- **MCP sessions**, one per connected client, built on the official MCP Swift SDK. Each session lists only the tools
  that are on, and sends `tools/list_changed` when you change a switch.
- **The policy**: which tools are on, hidden mailboxes, sending limits, allowed and trusted recipients, pause. One
  JSON item in the data protection Keychain.
- **The approval desk**, the only place that can produce an approved message or an approved deletion. It shows a
  panel, waits for your choice for up to two minutes, then asks for Touch ID. One panel at a time. A batch of drafts
  gets one panel, fifteen minutes (up to an hour for thousands of emails) and one Touch ID, and each email it
  approves is still bound to its own SHA-256, kept as an `ApprovedClaim` that only the desk makes.
- **The batch board**, one for the app: batches of drafts being saved and approved emails waiting for their turn,
  each run as a task that spaces the emails, waits for room in the limits, and holds while Postern is paused. Each
  email is composed again from its draft when it leaves and must redeem its claim. An approved send batch is sealed
  on disk as it goes (`SealedBatchStore`, ChaCha20-Poly1305 under a Keychain key); after a restart it waits in the
  Overview until you resume it with Touch ID. The board also keeps a single email from reaching the panel twice.
- **The Bridge clients**: IMAP and SMTP on SwiftNIO, TLS with the pinned certificate, STARTTLS or TLS from the first
  byte depending on the port.
- **The activity log**: one JSON line per call, each chained to the previous one by its SHA-256, the latest hash kept
  in the Keychain.
- **The window**, in SwiftUI.

### How the core starts

The core is registered as a launch agent with `SMAppService`. Its plist declares two Mach services:

- `<team>.ch.rubencatalao.postern.core`, for relays,
- `<team>.ch.rubencatalao.postern.app`, for the window.

launchd starts the core when a relay connects. When you open Postern from the Finder or the Dock, macOS starts a
second copy of the app; that copy asks the core, on the window service, to show its window, hands it the focus and
quits. So there is only ever one Postern: one policy in memory, one menu bar icon, one Dock icon while the window is
open. If the background item is turned off in Login Items, the copy you opened shows the window itself and says so.

launchd keeps the plist it read when the agent was registered. Whenever the plist changes, `AppHandoff.agentVersion`
goes up, and the next copy opened from the Finder or the Dock registers the agent again before it hands over.

### Updates

Sparkle 2 runs in the core, the copy that stays. It reads the signed feed at
`https://getpostern.vercel.app/appcast.xml`, once a day if you allowed it or when you choose Check for Updates, and
downloads the disk image from GitHub Releases. It checks the image's EdDSA signature against `SUPublicEDKey` before
opening it, then waits for "Install and Relaunch": updates never install silently. Postern is sandboxed, so Sparkle's
installer launcher service, inside `Sparkle.framework`, does the install outside the sandbox. It quits the core,
replaces the app and opens the new one; that copy is not the agent, so it registers the agent again if its plist
changed and hands over to it, as above.

## The parser: `PosternParser.xpc`

An XPC service embedded in the app, with App Sandbox and no other entitlement: it cannot open a connection, read
the Keychain or touch a file. It receives the raw bytes of one message and returns either a sanitized structure
(headers, cleaned text, links, attachment list, sender verdict) or the bytes of one attachment. The core never
decodes mail itself.

## A read, step by step

1. The client calls `get_message` with an id.
2. The session checks that the tool is on, that the mailbox is not hidden and that Postern is not paused.
3. The core fetches the raw message from Bridge, refusing anything over 25 MB before downloading it.
4. The parser decodes and cleans it.
5. The session wraps the content in the untrusted envelope with a fresh random marker and returns it.
6. The activity log records the time, the app, the tool, the result and the count.

## A send, step by step

1. The client calls `reply_to_message`.
2. The session checks the switch, the recipients against the allowed list, and the hourly and daily limits.
3. It builds the message, cleaned of invisible characters, and asks the desk.
4. The desk shows the panel with the whole message, the provenance warnings and the attachments, and waits.
5. You choose Send, then pass Touch ID. The desk returns an `ApprovedMessage` bound to the message's SHA-256.
6. The SMTP client sends exactly those bytes. Bcc recipients get the email but never appear in its headers.

## The Drive (Mac)

`DriveAccess`, in the app, keeps the folder you chose as a security-scoped bookmark in the Keychain and opens it for
the core. `DriveFolder`, in PosternCore, does the file work: it checks every path part by part, reads a file away from
the sessions' threads and hands its bytes to the parser for text, writes with `O_EXCL`, and copies files between the
folder and `~/Downloads/Postern`. The ten tools live in `PosternServer/DriveTools.swift` and appear only once a folder
is chosen. Moving files to the Trash goes through the desk, with a panel of its own, like deleting mail. Proton
Drive's app syncs the folder; Postern never talks to Proton Drive's servers.

## Code layout

The app targets live at the root (`App`, `ParserService`, `Relay`, `Shared`). Everything testable lives in the Swift
package `Packages/PosternKit`, split by responsibility; see [CONTRIBUTING.md](../CONTRIBUTING.md#project-layout).
The Xcode project is generated from `project.yml` by XcodeGen.

## Linux and Windows

The same three processes, with what each system offers in place of XPC, the Keychain and Touch ID. The code lives in
`Packages/PosternDesktop`; the core logic is `PosternCore`, shared with the Mac.

```mermaid
flowchart TB
    app["MCP app"] -- "stdio" --> relay["postern-mcp"]
    relay -- "Unix socket (Linux) or named pipe (Windows),<br>this user only" --> core["postern-core<br>PosternCore · policy · desk<br>activity log"]
    ui["postern-app (GTK) or postern (command line)"] -- "same channel,<br>control messages" --> core
    core -- "one process per message,<br>request on stdin, answer on stdout" --> parser["postern-parser<br>seccomp + Landlock (Linux)<br>AppContainer + job (Windows)"]
    core -- "pkcheck (Linux)<br>postern-hello, Windows Hello (Windows)" --> proof["The system's proof<br>that you approved"]
    core -- "IMAP and SMTP over TLS,<br>pinned certificate" --> bridge["Proton Mail Bridge"]
```

- **`postern-core`** starts per user: systemd's `postern.socket` starts it on the first connection on Linux, and the
  first relay or the command line starts it otherwise. It hosts `PosternCore` with the system's secret store (Secret
  Service through libsecret on Linux, DPAPI files on Windows), and refuses connections from any other user
  (`SO_PEERCRED`, the pipe's access list).
- **`postern-mcp`** is the same relay as on the Mac: lines between stdio and the core. Its first line tells the core it
  is a relay and which app launched it (`/proc/<parent>/comm` on Linux, the parent process on Windows).
- **The interfaces** speak the control protocol (`ControlWire`): newline-delimited JSON requests, answers, and events
  such as `changed` and `approval`. They show and ask; the core decides. A change that gives apps more, and every
  email or deletion a user approves, is proved by the system itself: `pkcheck` against polkit's
  `ch.rubencatalao.postern.approve` and `.change-policy` actions (both `auth_self`), or a Windows Hello signature made
  by `postern-hello` over a fresh challenge and checked against the public key pinned at setup.
- **`postern-parser`** reads one message per process. On Linux it loads what it needs, then locks itself in before
  reading a byte (`PR_SET_NO_NEW_PRIVS`, Landlock with no file or TCP rights, a seccomp allowlist without `open`,
  `socket` or `execve`, limits on memory and CPU time). On Windows the core starts it in an AppContainer with no
  capability, inside a job.

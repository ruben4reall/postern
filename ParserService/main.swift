import Foundation
import PosternMail
import PosternModel

// PosternParser.xpc: decodes and sanitizes raw messages. It runs in the App Sandbox with no entitlement at all,
// so a message crafted to exploit the parser lands in a process with no network, no Keychain and no files.

/// Ends the service when a reading runs past its time. A message built to make the reader loop would otherwise keep
/// a core busy for good, and hold up every later message on the same connection. The core has already given up on
/// that reading; launchd starts a fresh service for the next one.
enum Watchdog {
    static func guarding<T>(seconds: Int, _ work: () throws -> T) rethrows -> T {
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + .seconds(seconds))
        timer.setEventHandler { exit(0) }
        timer.resume()
        defer { timer.cancel() }
        return try work()
    }
}

final class Parser: NSObject, ParserXPC {
    func sanitize(_ raw: Data, maxChars: Int, reply: @escaping @Sendable (Data?, String?) -> Void) {
        Watchdog.guarding(seconds: 25) { sanitizeNow(raw, maxChars: maxChars, reply: reply) }
    }

    private func sanitizeNow(_ raw: Data, maxChars: Int, reply: @escaping @Sendable (Data?, String?) -> Void) {
        do {
            let message = try MessageSanitizer.sanitize(raw: raw, maxChars: maxChars)
            reply(try JSONEncoder().encode(message), nil)
        } catch {
            reply(nil, String(describing: error))
        }
    }
}

extension Parser {
    func attachment(_ raw: Data, index: Int, reply: @escaping @Sendable (Data?, String?, String?, String?) -> Void) {
        Watchdog.guarding(seconds: 35) { attachmentNow(raw, index: index, reply: reply) }
    }

    private func attachmentNow(_ raw: Data, index: Int, reply: @escaping @Sendable (Data?, String?, String?, String?) -> Void) {
        do {
            let file = try MessageSanitizer.attachment(raw: raw, index: index)
            reply(file.data, file.filename, file.mimeType, nil)
        } catch {
            reply(nil, nil, nil, String(describing: error))
        }
    }
}

extension Parser {
    func readAttachment(_ raw: Data, index: Int, maxChars: Int, reply: @escaping @Sendable (Data?, String?) -> Void) {
        Watchdog.guarding(seconds: 95) { readAttachmentNow(raw, index: index, maxChars: maxChars, reply: reply) }
    }

    private func readAttachmentNow(_ raw: Data, index: Int, maxChars: Int, reply: @escaping @Sendable (Data?, String?) -> Void) {
        do {
            let content = try MessageSanitizer.readAttachment(raw: raw, index: index, maxChars: maxChars)
            reply(try JSONEncoder().encode(content), nil)
        } catch let failure as AttachmentReader.Failure {
            reply(nil, failure.description)
        } catch {
            reply(nil, "There is no attachment \(index) in this message, or it could not be read.")
        }
    }
}

final class Delegate: NSObject, NSXPCListenerDelegate {
    let parser = Parser()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement(PosternXPC.teamRequirement)
        connection.exportedInterface = NSXPCInterface(with: ParserXPC.self)
        connection.exportedObject = parser
        connection.resume()
        return true
    }
}

let delegate = Delegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()

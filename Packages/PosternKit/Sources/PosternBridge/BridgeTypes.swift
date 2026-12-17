import Foundation

/// How a Bridge port starts TLS. Bridge lets the user pick either mode for each port.
public enum TLSMode: String, Codable, Sendable {
    /// Plain greeting, then `STARTTLS`.
    case startTLS
    /// TLS from the first byte (Bridge calls it "SSL").
    case implicit
}

public struct BridgePort: Codable, Sendable, Equatable {
    public var port: Int
    public var mode: TLSMode

    public init(port: Int, mode: TLSMode) {
        self.port = port
        self.mode = mode
    }
}

public struct BridgeEndpoint: Codable, Sendable, Equatable {
    /// Always the loopback address: Postern never talks to Bridge over a network.
    public var host = "127.0.0.1"
    public var imap: BridgePort
    public var smtp: BridgePort

    public init(imap: BridgePort, smtp: BridgePort) {
        self.imap = imap
        self.smtp = smtp
    }
}

/// SHA-256 of the DER certificate Bridge presented when the user trusted it.
public struct CertificatePin: Codable, Sendable, Equatable {
    public let sha256Hex: String

    public init(sha256Hex: String) {
        self.sha256Hex = sha256Hex.lowercased().replacingOccurrences(of: ":", with: "")
    }

    /// `7F:21:93:...`, the form Bridge and openssl show.
    public var display: String {
        stride(from: 0, to: sha256Hex.count, by: 2).map { offset -> String in
            let start = sha256Hex.index(sha256Hex.startIndex, offsetBy: offset)
            return String(sha256Hex[start..<sha256Hex.index(start, offsetBy: 2)]).uppercased()
        }.joined(separator: ":")
    }
}

public struct BridgeCredentials: Codable, Sendable, Equatable {
    public let username: String
    public let password: String

    public init(username: String, password: String) {
        self.username = username
        self.password = password
    }
}

public enum BridgeError: Error, Equatable, Sendable {
    case unreachable
    case notBridge(String)
    case certificateMismatch(actual: String)
    case starttlsRefused
    case tlsFailed(String)
    case authenticationFailed
    case commandFailed(String)
    case timeout
    case mailboxNotFound(String)
    case staleUIDValidity
    case tooLarge
    /// The connection broke after the message was handed to Bridge, before Bridge said it took it: it may have left.
    case sendInterrupted
    /// Bridge took the connection but never answered the login: its IMAP side is frozen, as seen on 17.12.2026 with
    /// Bridge 3.27.2, where one CREATE never finished and every later login waited behind it. Only a restart of
    /// Bridge clears it, so Postern says so instead of opening more sessions that would wait too.
    case stuck
    /// The connection broke after a command that changes mail was sent: it may have been applied in part. Postern
    /// never replays such an operation on its own, since a move into Trash from a view Bridge has not updated yet
    /// erases the message for good.
    case changeInterrupted
}

extension BridgeError {
    /// Bridge passes Proton's refusal on in its SMTP reply, as in "554 5.0.0 Error: transaction failed, blame it on
    /// the weather: Hourly external limit reached": the account reached Proton's own sending limit, hourly or daily.
    /// The email did not leave, and Proton asks to wait an hour before sending again.
    public var isProtonSendingLimit: Bool {
        guard case .commandFailed(let reply) = self, reply.hasPrefix("SMTP 4") || reply.hasPrefix("SMTP 5") else { return false }
        // Proton's words name a sending limit; a size limit says nothing about the account and must not hold a batch.
        let text = reply.lowercased()
        guard !isProtonSendingBlock else { return false }
        return text.contains("limit reached") || text.contains("sending limit")
    }

    /// Proton stopped the account from sending for a while ("temporarily banned from sending", up to 48 hours),
    /// usually after a burst of mail that looked like spam. Every email would be refused the same way until it lifts.
    public var isProtonSendingBlock: Bool {
        guard case .commandFailed(let reply) = self, reply.hasPrefix("SMTP 4") || reply.hasPrefix("SMTP 5") else { return false }
        let text = reply.lowercased()
        return text.contains("banned") || text.contains("blocked from sending") || text.contains("sending is disabled")
            || text.contains("sending has been disabled") || text.contains("suspended from sending")
    }
}

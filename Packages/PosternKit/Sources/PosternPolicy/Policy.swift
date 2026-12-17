import PosternModel

/// What the user allows. Lives in the Keychain; only Postern's own interface changes it.
public struct Policy: Codable, Sendable, Equatable {
    public var enabledTools: Set<ToolID>
    /// Mailboxes the client never sees, by display name.
    public var hiddenMailboxes: Set<String>
    /// Every tool is suspended: the list is empty and calls are refused.
    public var paused: Bool
    /// Pause as soon as the screen locks.
    public var pauseWhenLocked: Bool
    /// Accept the Mac's password when Touch ID or an Apple Watch is not available.
    public var allowPasswordFallback: Bool
    /// Sends whose every recipient is here skip the approval panel. Empty by default.
    public var trustedRecipients: Set<String>
    /// When not empty, nobody else can receive mail through Postern.
    public var allowedRecipients: Set<String>
    public var sendsPerHour: Int
    public var sendsPerDay: Int
    /// Addresses of the Proton account, besides the one Bridge signs in with, that apps may send from.
    public var senderAddresses: Set<String>

    public static let defaultSendsPerHour = 10
    public static let defaultSendsPerDay = 30
    /// The most the user can allow. Proton sets no fixed limit on paid plans, but an account that sends more than this
    /// looks like bulk mail, which Proton may stop.
    public static let maxSendsPerHour = 300
    public static let maxSendsPerDay = 1000

    /// Limits as Postern keeps them: one an hour at least, the ceilings at most, and a day never below an hour.
    public static func clampedLimits(perHour: Int, perDay: Int) -> (perHour: Int, perDay: Int) {
        let hour = max(1, min(perHour, maxSendsPerHour))
        return (hour, max(hour, min(perDay, maxSendsPerDay)))
    }

    public init(
        enabledTools: Set<ToolID>, hiddenMailboxes: Set<String> = [], paused: Bool = false,
        pauseWhenLocked: Bool = false, allowPasswordFallback: Bool = false, trustedRecipients: Set<String> = [],
        allowedRecipients: Set<String> = [], sendsPerHour: Int = Policy.defaultSendsPerHour,
        sendsPerDay: Int = Policy.defaultSendsPerDay, senderAddresses: Set<String> = []
    ) {
        self.enabledTools = enabledTools
        self.hiddenMailboxes = hiddenMailboxes
        self.paused = paused
        self.pauseWhenLocked = pauseWhenLocked
        self.allowPasswordFallback = allowPasswordFallback
        self.trustedRecipients = Set(trustedRecipients.map { $0.lowercased() })
        self.allowedRecipients = Set(allowedRecipients.map { $0.lowercased() })
        self.sendsPerHour = sendsPerHour
        self.sendsPerDay = sendsPerDay
        self.senderAddresses = Set(senderAddresses.map { $0.lowercased() })
    }

    /// Fields added after the first release decode with their safe default, so an older policy still loads.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // A tool this version does not know, written by a newer one, is left out rather than losing the whole
        // policy: an unreadable policy would turn every tool off.
        enabledTools = Set(try container.decode([String].self, forKey: .enabledTools).compactMap(ToolID.init(rawValue:)))
        hiddenMailboxes = try container.decodeIfPresent(Set<String>.self, forKey: .hiddenMailboxes) ?? []
        paused = try container.decodeIfPresent(Bool.self, forKey: .paused) ?? false
        pauseWhenLocked = try container.decodeIfPresent(Bool.self, forKey: .pauseWhenLocked) ?? false
        allowPasswordFallback = try container.decodeIfPresent(Bool.self, forKey: .allowPasswordFallback) ?? false
        trustedRecipients = try container.decodeIfPresent(Set<String>.self, forKey: .trustedRecipients) ?? []
        allowedRecipients = try container.decodeIfPresent(Set<String>.self, forKey: .allowedRecipients) ?? []
        sendsPerHour = try container.decodeIfPresent(Int.self, forKey: .sendsPerHour) ?? Self.defaultSendsPerHour
        sendsPerDay = try container.decodeIfPresent(Int.self, forKey: .sendsPerDay) ?? Self.defaultSendsPerDay
        senderAddresses = try container.decodeIfPresent(Set<String>.self, forKey: .senderAddresses) ?? []
    }

    /// Whether this address may receive mail through Postern.
    public func mayReceive(_ email: String) -> Bool {
        allowedRecipients.isEmpty || allowedRecipients.contains(email.lowercased())
    }

    /// Nothing is allowed until the user turns tools on.
    public static let initial = Policy(enabledTools: [])

    /// What setup turns on: reading only. Saving attachments to disk has its own switch.
    public static let readOnly = Policy(enabledTools: [.listMailboxes, .searchMessages, .getMessage, .getThread])

    public func allows(_ tool: ToolID) -> Bool {
        guard !paused else { return false }
        if let owners = tool.companionOf { return !owners.isDisjoint(with: enabledTools) }
        return enabledTools.contains(tool)
    }

    /// `All Mail` and `Starred` show messages from every mailbox, so hiding any mailbox hides them too.
    public func isHidden(_ mailbox: String) -> Bool {
        if hiddenMailboxes.contains(mailbox) { return true }
        if !hiddenMailboxes.isEmpty && Self.aggregateViews.contains(mailbox) { return true }
        return false
    }

    public static let aggregateViews: Set<String> = ["All Mail", "Starred"]

    /// True when going from `old` to this policy gives clients more than they had, or weakens the proof asked of
    /// the user. Such a change needs the user's fingerprint; a change that only takes power away never does.
    public func addsPower(over old: Policy) -> Bool {
        if !enabledTools.isSubset(of: old.enabledTools) { return true }
        if !old.hiddenMailboxes.isSubset(of: hiddenMailboxes) { return true }
        if old.paused && !paused { return true }
        if old.pauseWhenLocked && !pauseWhenLocked { return true }
        if allowPasswordFallback && !old.allowPasswordFallback { return true }
        if !trustedRecipients.isSubset(of: old.trustedRecipients) { return true }
        if !old.allowedRecipients.isEmpty && (allowedRecipients.isEmpty || !allowedRecipients.isSubset(of: old.allowedRecipients)) {
            return true
        }
        if sendsPerHour > old.sendsPerHour || sendsPerDay > old.sendsPerDay { return true }
        if !senderAddresses.isSubset(of: old.senderAddresses) { return true }
        return false
    }
}

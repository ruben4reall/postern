import Foundation

/// The names that tell this copy of Postern apart. A development build (`project-dev.yml`, `scripts/build-dev.sh`)
/// takes its own bundle, Mach services, Keychain group, launch agent and folder, so it runs next to the Postern
/// someone relies on without reading its settings, answering its relays or writing over its client entries.
enum PosternVariant {
    #if POSTERN_DEV
    static let isDevelopment = true
    static let identifier = "ch.rubencatalao.postern-dev"
    static let appName = "Postern Dev"
    #else
    static let isDevelopment = false
    static let identifier = "ch.rubencatalao.postern"
    static let appName = "Postern"
    #endif

    static let team = "D8HG34L8XK"
    /// The application group, which prefixes the Mach service names, and the Keychain access group.
    static let group = "\(team).\(identifier)"
    static let launchAgentPlist = "\(identifier).core.plist"
    static let logSubsystem = identifier
}

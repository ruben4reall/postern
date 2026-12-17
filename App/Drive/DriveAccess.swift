import Foundation
import PosternCore
import PosternVault

/// The Drive folder the user shared with Postern: a security-scoped bookmark kept in the Keychain, opened once and
/// held open while Postern runs. Proton Drive's own app keeps the folder in sync; Postern only reaches files in it.
final class DriveAccess: @unchecked Sendable {
    static let shared = DriveAccess()

    private let lock = NSLock()
    private var opened: URL?
    private var lastTry = Date.distantPast

    private var vault: KeychainVault { KeychainVault(accessGroup: CoreState.accessGroup) }

    /// The folder, reachable by this process; nil when none was chosen, or while the Keychain is closed or the
    /// folder is gone. A failed attempt is tried again after a few seconds, not on every call.
    var folder: URL? {
        lock.withLock {
            if let opened { return opened }
            guard Date().timeIntervalSince(lastTry) > 5 else { return nil }
            lastTry = Date()
            opened = open()
            return opened
        }
    }

    /// Where Proton Drive's app keeps its folder, when it is installed: the place the chooser opens first. Postern
    /// is sandboxed, so its own home is its container: the real one holds CloudStorage. The sandbox may not let
    /// Postern list it; the chooser can still open there.
    static var suggestedFolder: URL? {
        let storage = ClientConnector.realHome.appendingPathComponent("Library/CloudStorage", isDirectory: true)
        let found = (try? FileManager.default.contentsOfDirectory(at: storage, includingPropertiesForKeys: nil)) ?? []
        return found.first { isProtonDrive($0.lastPathComponent) } ?? storage
    }

    /// The folder macOS makes for Proton Drive's app in CloudStorage, such as `ProtonDrive-name@proton.me-folder`.
    static func isProtonDrive(_ name: String) -> Bool {
        name.replacingOccurrences(of: " ", with: "").lowercased().hasPrefix("protondrive")
    }

    /// Whether a folder is inside the one Proton Drive's app keeps in sync, so files written there reach the Drive.
    static func isSynced(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents
        guard let index = parts.lastIndex(of: "CloudStorage"), index > 0, parts[index - 1] == "Library",
              index + 1 < parts.count else { return false }
        return isProtonDrive(parts[index + 1])
    }

    /// Keeps the folder the user picked in the chooser, which this process may reach until it quits.
    func choose(_ url: URL) throws {
        let data = try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        try vault.set(data, for: .driveFolder)
        reset()
    }

    func forget() throws {
        try vault.remove(.driveFolder)
        reset()
    }

    private func reset() {
        lock.withLock {
            opened?.stopAccessingSecurityScopedResource()
            opened = nil
            lastTry = .distantPast
        }
        CoreState.shared.driveChanged()
    }

    private func open() -> URL? {
        guard let data = try? vault.data(for: .driveFolder) else { return nil }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale),
              url.startAccessingSecurityScopedResource() else { return nil }
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder), isFolder.boolValue else {
            url.stopAccessingSecurityScopedResource()
            return nil
        }
        if stale, let fresh = try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil) {
            try? vault.set(fresh, for: .driveFolder)
        }
        return url
    }
}

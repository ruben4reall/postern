import Foundation
import PosternApproval
import PosternCompose
import PosternModel

/// A file or folder of the Drive folder the user shared with Postern, by its path from that folder.
public struct DriveEntry: Sendable, Equatable {
    /// Folders separated by `/`, such as `Invoices/2026/Phone bill.pdf`. Empty for the shared folder itself.
    public let path: String
    public let isFolder: Bool
    public let size: Int?
    public let modified: Date?
    /// False for a file that is only in the cloud: reading it downloads it first.
    public let downloaded: Bool?

    public init(path: String, isFolder: Bool, size: Int?, modified: Date?, downloaded: Bool?) {
        self.path = path
        self.isFolder = isFolder
        self.size = size
        self.modified = modified
        self.downloaded = downloaded
    }

    public var name: String { path.split(separator: "/").last.map(String.init) ?? "" }
}

/// What `drive_search_files` looks for.
public struct DriveQuery: Sendable, Equatable {
    /// Part of the name, in any case and without minding accents.
    public var name: String?
    /// Extensions without the dot, such as `pdf`.
    public var extensions: Set<String> = []
    /// Where to look: a folder path, or the whole shared folder when empty.
    public var folder: String = ""
    public var modifiedSince: Date?

    public init(name: String? = nil, extensions: Set<String> = [], folder: String = "", modifiedSince: Date? = nil) {
        self.name = name
        self.extensions = extensions
        self.folder = folder
        self.modifiedSince = modifiedSince
    }
}

/// The Drive folder the user shared with Postern: the folder that Proton Drive's own app keeps in sync, or a folder
/// inside it. Postern never talks to Proton Drive's servers; the official app does, as Bridge does for mail.
/// Every path stays inside the shared folder: no `..`, no hidden name, no link followed.
public protocol DriveBackend: Sendable {
    /// The shared folder's name, as the user sees it in the Finder.
    var rootName: String { get }
    func list(_ folder: String, depth: Int, limit: Int) throws -> (items: [DriveEntry], truncated: Bool)
    func search(_ query: DriveQuery, limit: Int) throws -> (items: [DriveEntry], truncated: Bool)
    /// The text of a file, read by the sandboxed reader like an attachment.
    func read(_ path: String, maxChars: Int) async throws -> (entry: DriveEntry, content: AttachmentContent)
    /// A file as it is, to attach it to an email: 20 MB at most, the most an email carries.
    func attachment(_ path: String) async throws -> OutgoingAttachment
    /// Copies a file into the Postern folder of Downloads, marked as downloaded. A taken name gets a number.
    func export(_ path: String) async throws -> SavedAttachment
    func createFolder(_ path: String) throws -> DriveEntry
    /// Writes a new file. Never replaces one: `numbered` picks the next free name (`Name 2.pdf`) instead of refusing.
    func write(_ data: Data, to path: String, numbered: Bool) throws -> DriveEntry
    /// Copies a file the user put in Downloads › Postern › Outbox (a name as list_outbox gives it) into a folder.
    /// A taken name gets a number; nothing is replaced.
    func importFromOutbox(_ name: String, toFolder folder: String) throws -> DriveEntry
    /// Moves or renames a file or folder. Never replaces one.
    func move(_ path: String, toFolder folder: String?, newName: String?) throws -> DriveEntry
    /// The entries of these paths, to show on the approval panel. Throws for a path that does not exist.
    func entries(_ paths: [String]) throws -> [DriveEntry]
    /// Moves approved items to the Trash, where the Finder or Proton Drive can bring them back.
    func trash(_ approved: ApprovedFileDeletion) throws -> [String]
}

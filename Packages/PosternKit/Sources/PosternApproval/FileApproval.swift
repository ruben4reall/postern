#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

/// One file or folder a request would move to the Trash, as the panel lists it.
public struct FileItem: Sendable, Equatable, Identifiable {
    public var id: String { path }
    public let path: String
    public let isFolder: Bool
    public let size: Int?
    public let modified: Date?

    public init(path: String, isFolder: Bool, size: Int?, modified: Date?) {
        self.path = path
        self.isFolder = isFolder
        self.size = size
        self.modified = modified
    }
}

/// Moving files of the shared Drive folder to the Trash.
public struct FileDeletionRequest: Sendable, Identifiable {
    public let id = UUID()
    public let tool: String
    public let client: String
    /// The shared folder's name, so the panel says where the files are.
    public let folder: String
    public let items: [FileItem]
    /// Binds the approval to these exact paths.
    public let digest: String

    public init(tool: String, client: String, folder: String, items: [FileItem]) {
        self.tool = tool
        self.client = client
        self.folder = folder
        self.items = items
        self.digest = Self.digest(items.map(\.path))
    }

    static func digest(_ paths: [String]) -> String {
        let text = "drive-trash:" + paths.joined(separator: "\n")
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// Files the user approved moving to the Trash. Only `ApprovalDesk` makes one; the Drive folder trashes nothing else.
public struct ApprovedFileDeletion: Sendable {
    public let paths: [String]

    init(_ request: FileDeletionRequest) {
        paths = request.items.map(\.path)
    }
}

extension ApprovalPresenter {
    /// A system whose interface has no panel for files yet refuses, so nothing is deleted without one.
    public func presentFileDeletion(_ request: FileDeletionRequest, deadline: Date) async -> ApprovalIntent {
        .reject(reason: "Postern on this system cannot show files for approval yet.")
    }
}

public enum FileDeletionOutcome: Sendable {
    case approved(ApprovedFileDeletion)
    case rejected(reason: String?)
    case expired
    case notAuthenticated
}

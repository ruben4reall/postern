// The Mac only for now: there, Proton Drive's app keeps the folder in sync. Linux has no such app, and Postern on
// Windows does not offer the Drive tools yet.
#if os(macOS)
import Darwin
import Foundation
import PosternApproval
import PosternCompose
import PosternModel
import PosternServer
import UniformTypeIdentifiers

/// The Drive folder the user shared with Postern, on disk. Proton Drive's app keeps it in sync; Postern only reads
/// and writes files in it, inside the limits below, and never follows a link out of it.
public final class DriveFolder: DriveBackend, @unchecked Sendable {
    /// Read as one attachment of a message, which the reader takes up to 25 MB in base64.
    public static let maxReadBytes = 17_000_000
    public static let maxWriteBytes = 20_000_000
    public static let maxDepth = 12
    /// What one listing or search walks at most, so a huge Drive cannot keep the core busy.
    static let maxVisited = 20_000
    /// Files the Mac runs or opens as a program on a double-click. An app may not write them into the Drive.
    static let blockedExtensions: Set<String> = [
        "app", "command", "tool", "sh", "zsh", "bash", "csh", "ksh", "pkg", "mpkg", "dmg", "terminal", "workflow",
        "action", "scpt", "scptd", "applescript", "webloc", "inetloc", "fileloc", "jar", "prefpane", "kext", "plugin",
        "dylib", "so", "bundle", "osax", "mobileconfig", "url", "desktop", "exe", "msi", "bat", "cmd", "ps1", "vbs", "lnk",
    ]

    let root: URL
    private let reader: any MessageReading

    /// - Parameter root: the shared folder, already reachable by this process (on the Mac, through the
    ///   security-scoped bookmark the user's choice created).
    public init(root: URL, reader: any MessageReading) {
        self.root = root.standardizedFileURL.resolvingSymlinksInPath()
        self.reader = reader
    }

    public var rootName: String {
        (try? root.resourceValues(forKeys: [.localizedNameKey]).localizedName) ?? root.lastPathComponent
    }

    // MARK: Paths

    /// The parts of a path inside the shared folder: no `..`, no hidden or unsafe name, no more than 12 levels.
    static func parts(_ path: String) throws -> [String] {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if trimmed.isEmpty || trimmed == "." { return [] }
        let parts = trimmed.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        guard parts.count <= maxDepth,
              parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") && $0 == PosternFolders.safeName($0) }) else {
            throw PosternError(.invalidArgument, "\(path) is not a path Postern accepts: folders separated by /, from the shared folder, without .. or hidden names.")
        }
        return parts
    }

    static func joined(_ parts: [String]) -> String { parts.joined(separator: "/") }

    private enum Expect { case existing, new }

    /// The URL of a path, checked on the way: every part that exists is a real file or folder, never a link. With
    /// `.new`, the last part must not exist yet and its folder must.
    private func url(_ parts: [String], _ expect: Expect) throws -> URL {
        var url = root
        for (index, part) in parts.enumerated() {
            url.appendPathComponent(part)
            var info = stat()
            let last = index == parts.count - 1
            guard lstat(url.path, &info) == 0 else {
                if last && expect == .new { return url }
                throw PosternError(.notFound, "\(Self.joined(Array(parts.prefix(index + 1)))) is not in the shared Drive folder.")
            }
            guard (info.st_mode & S_IFMT) != S_IFLNK else {
                throw PosternError(.invalidArgument, "\(Self.joined(Array(parts.prefix(index + 1)))) is a link; Postern does not follow links.")
            }
            if !last && (info.st_mode & S_IFMT) != S_IFDIR {
                throw PosternError(.notFound, "\(Self.joined(Array(parts.prefix(index + 1)))) is not a folder.")
            }
            if last && expect == .new {
                throw PosternError(.invalidArgument, "\(Self.joined(parts)) already exists. Postern never replaces a file; choose another name.")
            }
        }
        return url
    }

    private func entry(_ url: URL, path: String) -> DriveEntry? {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey, .ubiquitousItemDownloadingStatusKey]
        guard let values = try? url.resourceValues(forKeys: keys), values.isSymbolicLink != true else { return nil }
        let folder = values.isDirectory == true
        var downloaded: Bool?
        if !folder, let status = values.ubiquitousItemDownloadingStatus { downloaded = status != .notDownloaded }
        return DriveEntry(path: path, isFolder: folder, size: folder ? nil : values.fileSize, modified: values.contentModificationDate, downloaded: downloaded)
    }

    // MARK: Reading

    public func list(_ folder: String, depth: Int, limit: Int) throws -> (items: [DriveEntry], truncated: Bool) {
        let start = try Self.parts(folder)
        let base = try url(start, .existing)
        guard entry(base, path: Self.joined(start))?.isFolder == true else {
            throw PosternError(.invalidArgument, "\(folder) is a file; drive_read_file reads it.")
        }
        var found: [DriveEntry] = []
        var visited = 0
        var truncated = false
        func visit(_ url: URL, _ parts: [String], _ level: Int) {
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]
            ) else { return }
            for child in children.sorted(by: { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }) {
                visited += 1
                guard found.count < limit, visited < Self.maxVisited else { truncated = true; return }
                let name = child.lastPathComponent
                guard name == PosternFolders.safeName(name), let item = entry(child, path: Self.joined(parts + [name])) else { continue }
                found.append(item)
                if item.isFolder, level < depth { visit(child, parts + [name], level + 1) }
            }
        }
        visit(base, start, 1)
        return (found, truncated)
    }

    public func search(_ query: DriveQuery, limit: Int) throws -> (items: [DriveEntry], truncated: Bool) {
        let start = try Self.parts(query.folder)
        let base = try url(start, .existing)
        let needle = query.name?.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let extensions = Set(query.extensions.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) })
        var found: [DriveEntry] = []
        var visited = 0
        var truncated = false
        func visit(_ url: URL, _ parts: [String]) {
            guard parts.count < Self.maxDepth, let children = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey], options: [.skipsHiddenFiles]
            ) else { return }
            for child in children {
                visited += 1
                guard visited < Self.maxVisited else { truncated = true; return }
                let name = child.lastPathComponent
                guard name == PosternFolders.safeName(name), let item = entry(child, path: Self.joined(parts + [name])) else { continue }
                if Self.matches(item, needle: needle, extensions: extensions, since: query.modifiedSince) {
                    found.append(item)
                }
                if item.isFolder { visit(child, parts + [name]) }
            }
        }
        visit(base, start)
        let newest = found.sorted { ($0.modified ?? .distantPast) > ($1.modified ?? .distantPast) }
        return (Array(newest.prefix(limit)), truncated || newest.count > limit)
    }

    static func matches(_ item: DriveEntry, needle: String?, extensions: Set<String>, since: Date?) -> Bool {
        if let needle, !needle.isEmpty,
           !item.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(needle) { return false }
        if !extensions.isEmpty {
            guard !item.isFolder, extensions.contains((item.name as NSString).pathExtension.lowercased()) else { return false }
        }
        if let since, (item.modified ?? .distantPast) < since { return false }
        return true
    }

    public func read(_ path: String, maxChars: Int) async throws -> (entry: DriveEntry, content: AttachmentContent) {
        let (item, data) = try await bytes(path, limit: Self.maxReadBytes, limitText: "17 MB, which Postern reads at most")
        let mimeType = Self.mimeType(of: item.name)
        // The file is read like an attachment, in the sandboxed reader: a PDF or an image crafted against PDFKit or
        // ImageIO never runs in the core.
        var content = try await ReaderCall.run(seconds: 100, timeoutMessage: "Reading \(item.name) took too long.") { [reader] in
            try await reader.readAttachment(Self.envelope(data, mimeType: mimeType, ext: (item.name as NSString).pathExtension), index: 1, maxChars: maxChars)
        }
        content.filename = item.name
        return (item, content)
    }

    public func attachment(_ path: String) async throws -> OutgoingAttachment {
        let (item, data) = try await bytes(path, limit: OutgoingMessage.maxAttachmentBytes, limitText: "20 MB, the most an email carries")
        do {
            return try OutgoingAttachment.make(filename: item.name, data: data)
        } catch {
            throw PosternError(.invalidArgument, "\(item.path) cannot be attached: its name is not one an email can carry.")
        }
    }

    public func export(_ path: String) async throws -> SavedAttachment {
        let parts = try Self.parts(path)
        if let name = parts.last { try Self.refuseProgram(name, "copy") }
        let (item, data) = try await bytes(path, limit: Self.maxWriteBytes, limitText: "20 MB, which Postern copies at most")
        return try PosternFolders.save(data, suggestedName: item.name, mimeType: Self.mimeType(of: item.name))
    }

    /// The bytes of a file, read off Swift's own threads: a file only in the cloud is downloaded by Proton Drive's
    /// app while open() waits, within two minutes.
    private func bytes(_ path: String, limit: Int, limitText: String) async throws -> (DriveEntry, Data) {
        let parts = try Self.parts(path)
        guard !parts.isEmpty else { throw PosternError(.invalidArgument, "path names a file, such as Factures/2026/facture.pdf.") }
        let url = try url(parts, .existing)
        guard let item = entry(url, path: Self.joined(parts)), !item.isFolder else {
            throw PosternError(.invalidArgument, "\(path) is a folder; drive_list_files lists it.")
        }
        let data = try await ReaderCall.run(seconds: 120, timeoutMessage: "\(item.name) took too long to come down from Proton Drive.") {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .userInitiated).async {
                    continuation.resume(with: Result { try Self.readPlainFile(url, name: item.path, limit: limit, limitText: limitText) })
                }
            }
        }
        return (item, data)
    }

    /// One file as the only attachment of a message, which is what the sandboxed reader reads.
    static func envelope(_ data: Data, mimeType: String, ext: String) -> Data {
        let boundary = "postern-drive-" + UUID().uuidString
        let safeExt = ext.unicodeScalars.allSatisfy { $0.isASCII && ($0.properties.isAlphabetic || ("0"..."9").contains($0)) } ? ext.lowercased() : "bin"
        var text = "MIME-Version: 1.0\r\nContent-Type: multipart/mixed; boundary=\"\(boundary)\"\r\n\r\n"
        text += "--\(boundary)\r\nContent-Type: text/plain; charset=utf-8\r\n\r\nDrive file\r\n"
        text += "--\(boundary)\r\nContent-Type: \(mimeType)\r\nContent-Disposition: attachment; filename=\"file.\(safeExt)\"\r\n"
        text += "Content-Transfer-Encoding: base64\r\n\r\n"
        text += data.base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        text += "\r\n--\(boundary)--\r\n"
        return Data(text.utf8)
    }

    static func mimeType(of name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        if let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType { return mime }
        switch ext {
        case "pdf": return "application/pdf"
        case "txt", "md", "log": return "text/plain"
        case "csv": return "text/csv"
        case "html", "htm": return "text/html"
        case "json": return "application/json"
        case "png": return "image/png"
        case "jpg", "jpeg": return "image/jpeg"
        default: return "application/octet-stream"
        }
    }

    /// A regular file with a single name, opened without following a link: neither a link swapped in after the
    /// checks nor a hard link to a file outside the folder is read.
    static func readPlainFile(_ url: URL, name: String, limit: Int, limitText: String) throws -> Data {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else { throw PosternError(.notFound, "\(name) could not be opened.") }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG, info.st_nlink == 1 else {
            throw PosternError(.invalidArgument, "\(name) is not a plain file.")
        }
        guard Int(info.st_size) <= limit else { throw PosternError(.tooLarge, "\(name) is larger than \(limitText).") }
        guard let data = try? handle.readToEnd() else { throw PosternError(.invalidArgument, "\(name) could not be read.") }
        return data
    }

    // MARK: Writing

    public func createFolder(_ path: String) throws -> DriveEntry {
        let parts = try Self.parts(path)
        guard !parts.isEmpty else { throw PosternError(.invalidArgument, "path names the new folder, such as Factures/2027.") }
        // Each missing folder on the way is made in turn, so none can be a link someone put there.
        var made: [String] = []
        for part in parts {
            made.append(part)
            var info = stat()
            let candidate = root.appendingPathComponent(Self.joined(made))
            if lstat(candidate.path, &info) == 0 {
                guard (info.st_mode & S_IFMT) == S_IFDIR else {
                    throw PosternError(.invalidArgument, "\(Self.joined(made)) exists and is not a folder.")
                }
                continue
            }
            let target = try url(made, .new)
            guard mkdir(target.path, 0o755) == 0 || errno == EEXIST else {
                throw PosternError(.invalidArgument, "\(Self.joined(made)) could not be created.")
            }
        }
        let final = try url(parts, .existing)
        guard let created = entry(final, path: Self.joined(parts)) else { throw PosternError(.notFound, "\(path) could not be read back.") }
        return created
    }

    public func write(_ data: Data, to path: String, numbered: Bool) throws -> DriveEntry {
        var parts = try Self.parts(path)
        guard let name = parts.last else { throw PosternError(.invalidArgument, "path names the new file, such as Factures/2026/facture.pdf.") }
        let ext = (name as NSString).pathExtension.lowercased()
        try Self.refuseProgram(name, "write")
        guard data.count <= Self.maxWriteBytes else { throw PosternError(.tooLarge, "A file Postern writes is at most 20 MB.") }
        if numbered {
            let base = (name as NSString).deletingPathExtension
            var counter = 2
            while (try? url(parts, .new)) == nil {
                guard counter < 1000 else { throw PosternError(.invalidArgument, "Too many files named \(name).") }
                parts[parts.count - 1] = ext.isEmpty ? "\(base) \(counter)" : "\(base) \(counter).\(ext)"
                counter += 1
            }
        }
        let target = try url(parts, .new)
        // O_EXCL: if a file appeared since the check, the write fails rather than replacing it.
        let descriptor = open(target.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else {
            throw PosternError(.invalidArgument, "\(Self.joined(parts)) could not be created\(errno == EEXIST ? ": it already exists" : "").")
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        do {
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            unlink(target.path)
            throw PosternError(.invalidArgument, "\(Self.joined(parts)) could not be written.")
        }
        PosternFolders.markDownloaded(target)
        guard let written = entry(target, path: Self.joined(parts)) else { throw PosternError(.notFound, "The new file could not be read back.") }
        return written
    }

    public func importFromOutbox(_ name: String, toFolder folder: String) throws -> DriveEntry {
        let file = try PosternFolders.outboxFile(named: name)
        return try write(file.data, to: Self.joined(try Self.parts(folder) + [PosternFolders.safeName(file.filename)]), numbered: true)
    }

    /// Files the Mac runs or opens as a program on a double-click: Postern neither writes nor copies them.
    static func refuseProgram(_ name: String, _ verb: String) throws {
        let ext = (name as NSString).pathExtension.lowercased()
        guard !blockedExtensions.contains(ext) else {
            throw PosternError(.invalidArgument, "Postern does not \(verb) .\(ext) files: the Mac could run them on a double-click.")
        }
    }

    public func move(_ path: String, toFolder folder: String?, newName: String?) throws -> DriveEntry {
        let source = try Self.parts(path)
        guard !source.isEmpty else { throw PosternError(.invalidArgument, "The shared folder itself cannot be moved.") }
        let from = try url(source, .existing)
        let destinationFolder = try folder.map(Self.parts) ?? Array(source.dropLast())
        let name = newName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? source[source.count - 1]
        guard name == PosternFolders.safeName(name), !name.hasPrefix(".") else {
            throw PosternError(.invalidArgument, "\(name) is not a name Postern accepts.")
        }
        let wasFolder = entry(from, path: path)?.isFolder == true
        if !wasFolder, Self.blockedExtensions.contains((name as NSString).pathExtension.lowercased()) {
            throw PosternError(.invalidArgument, "Postern does not name files .\((name as NSString).pathExtension): the Mac could run them.")
        }
        let target = destinationFolder + [name]
        guard !(target.count > source.count && Array(target.prefix(source.count)) == source) else {
            throw PosternError(.invalidArgument, "A folder cannot be moved inside itself.")
        }
        _ = try url(destinationFolder, .existing)
        let to = try url(target, .new)
        do {
            try FileManager.default.moveItem(at: from, to: to)
        } catch {
            throw PosternError(.invalidArgument, "\(path) could not be moved: \(error.localizedDescription)")
        }
        guard let moved = entry(to, path: Self.joined(target)) else { throw PosternError(.notFound, "The moved item could not be read back.") }
        return moved
    }

    // MARK: Trash

    public func entries(_ paths: [String]) throws -> [DriveEntry] {
        try paths.map { path in
            let parts = try Self.parts(path)
            guard !parts.isEmpty else { throw PosternError(.invalidArgument, "The shared folder itself cannot be deleted.") }
            let url = try url(parts, .existing)
            guard let item = entry(url, path: Self.joined(parts)) else { throw PosternError(.notFound, "\(path) could not be read.") }
            return item
        }
    }

    public func trash(_ approved: ApprovedFileDeletion) throws -> [String] {
        var done: [String] = []
        for path in approved.paths {
            guard let parts = try? Self.parts(path), !parts.isEmpty, let url = try? url(parts, .existing) else { continue }
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil { done.append(path) }
        }
        return done
    }
}
#endif

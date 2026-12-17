import Foundation
import MCP
import PosternApproval
import PosternModel
import PosternPolicy

/// The Drive folder the user shared with Postern. File names and contents are untrusted, like email: whoever shares a
/// folder or sends an attachment chose them. Nothing is ever replaced, and the Trash needs the user's approval.
struct DriveTools {
    let backend: any MailBackend
    let drive: any DriveBackend
    let policy: Policy
    let desk: ApprovalDesk?
    let client: String

    let renderer = UntrustedRenderer()

    static let defaultListed = 200
    static let maxListed = 1000
    static let defaultFound = 50
    static let maxFound = 500
    static let maxTrashed = 100

    func call(_ tool: ToolID, _ arguments: [String: Value]) async throws -> CallTool.Result {
        switch tool {
        case .driveListFiles: return try list(arguments)
        case .driveSearchFiles: return try search(arguments)
        case .driveReadFile: return try await read(arguments)
        case .driveExportFile: return try await export(arguments)
        case .driveCreateFolder: return try createFolder(arguments)
        case .driveWriteFile: return try write(arguments)
        case .driveImportFile: return try importFile(arguments)
        case .driveSaveAttachment: return try await saveAttachment(arguments)
        case .driveMove: return try move(arguments)
        case .driveTrashFiles: return try await trash(arguments)
        default: throw PosternError(.invalidArgument, "\(tool.rawValue) is not a Drive tool.")
        }
    }

    // MARK: Reading

    private func list(_ arguments: [String: Value]) throws -> CallTool.Result {
        let folder = string(arguments["folder"]) ?? ""
        let depth = min(max(int(arguments["depth"]) ?? 1, 1), 5)
        let limit = min(max(int(arguments["limit"]) ?? Self.defaultListed, 1), Self.maxListed)
        let (items, truncated) = try drive.list(folder, depth: depth, limit: limit)
        let place = folder.isEmpty ? drive.rootName : "\(drive.rootName)/\(folder)"
        var text = "\(items.count) item(s) in \(UntrustedRenderer.defuse(place))"
        if truncated { text += ", more not listed: narrow the folder or raise limit" }
        text += "."
        if !items.isEmpty { text += "\n" + renderer.wrap(items.map(line).joined(separator: "\n"), source: "Drive folder listing") }
        return result(text, [
            "folder": .string(UntrustedRenderer.defuse(folder)), "truncated": .bool(truncated),
            "items": .array(items.map(value)),
        ])
    }

    private func search(_ arguments: [String: Value]) throws -> CallTool.Result {
        var query = DriveQuery(name: string(arguments["name"]), folder: string(arguments["folder"]) ?? "")
        if case .array(let list)? = arguments["extensions"] {
            query.extensions = Set(list.compactMap { if case .string(let text) = $0 { text } else { nil } })
        }
        query.modifiedSince = try day(arguments["modified_since"], field: "modified_since")
        guard query.name != nil || !query.extensions.isEmpty || query.modifiedSince != nil else {
            throw PosternError(.invalidArgument, "Give name, extensions or modified_since; drive_list_files lists a folder.")
        }
        let limit = min(max(int(arguments["limit"]) ?? Self.defaultFound, 1), Self.maxFound)
        let (items, truncated) = try drive.search(query, limit: limit)
        var text = "\(items.count) item(s) found, newest first"
        if truncated { text += "; more match: narrow the search or raise limit" }
        text += "."
        if !items.isEmpty { text += "\n" + renderer.wrap(items.map(line).joined(separator: "\n"), source: "Drive search") }
        return result(text, ["truncated": .bool(truncated), "items": .array(items.map(value))])
    }

    private func read(_ arguments: [String: Value]) async throws -> CallTool.Result {
        let path = try required(arguments, "path", "path names a file, such as Invoices/2026/invoice.pdf.")
        let maxChars = min(max(int(arguments["max_chars"]) ?? 20_000, 500), 100_000)
        let (entry, content) = try await drive.read(path, maxChars: maxChars)
        var notes = ["\(UntrustedRenderer.defuse(entry.path)) (\(content.mimeType), \(content.size) bytes)"]
        if let pages = content.pages { notes.append("\(pages) page(s)") }
        if content.recognized { notes.append("text recognized on images: it may hold mistakes") }
        if content.truncated { notes.append("cut at \(maxChars) characters") }
        let body = content.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "(no text found)" : content.text
        let text = notes.joined(separator: ", ") + ".\n" + renderer.wrap(body, source: "Drive file")
        return result(text, [
            "untrusted_path": .string(UntrustedRenderer.defuse(entry.path)), "mime_type": .string(content.mimeType),
            "size": .int(content.size), "kind": .string(content.kind.rawValue), "pages": content.pages.map(Value.int) ?? .null,
            "recognized": .bool(content.recognized), "truncated": .bool(content.truncated),
            "untrusted_text": .string(UntrustedRenderer.defuse(content.text)),
        ])
    }

    private func export(_ arguments: [String: Value]) async throws -> CallTool.Result {
        let path = try required(arguments, "path", "path names a file, such as Invoices/2026/invoice.pdf.")
        let saved = try await drive.export(path)
        return result(
            "Copied \(UntrustedRenderer.defuse(path)) to \(UntrustedRenderer.defuse(saved.path)) (\(Self.size(saved.size))), marked as downloaded from the internet.",
            [
                "untrusted_path": .string(UntrustedRenderer.defuse(path)), "saved_path": .string(UntrustedRenderer.defuse(saved.path)),
                "size": .int(saved.size), "sha256": .string(saved.sha256),
            ]
        )
    }

    // MARK: Writing

    private func createFolder(_ arguments: [String: Value]) throws -> CallTool.Result {
        let path = try required(arguments, "path", "path names the new folder, such as Invoices/2027.")
        let made = try drive.createFolder(path)
        return result("Folder \(UntrustedRenderer.defuse(made.path)) is ready.", ["item": value(made)])
    }

    private func write(_ arguments: [String: Value]) throws -> CallTool.Result {
        let path = try required(arguments, "path", "path names the new file, such as Notes/summary.md.")
        let data: Data
        switch (arguments["text"], arguments["base64"]) {
        case (.string(let text)?, nil):
            data = Data(text.utf8)
        case (nil, .string(let encoded)?):
            guard let decoded = Data(base64Encoded: encoded, options: .ignoreUnknownCharacters) else {
                throw PosternError(.invalidArgument, "base64 is not valid base64.")
            }
            data = decoded
        default:
            throw PosternError(.invalidArgument, "Give text, or base64 for any other file; not both.")
        }
        let numbered = bool(arguments["rename_if_taken"]) ?? true
        let written = try drive.write(data, to: path, numbered: numbered)
        return result(
            "Wrote \(UntrustedRenderer.defuse(written.path)) (\(data.count) bytes). Proton Drive's app uploads it.",
            ["item": value(written)]
        )
    }

    private func importFile(_ arguments: [String: Value]) throws -> CallTool.Result {
        let name = try required(arguments, "name", "name is a file of Downloads › Postern › Outbox, as list_outbox gives it.")
        let folder = string(arguments["to_folder"]) ?? ""
        let imported = try drive.importFromOutbox(name, toFolder: folder)
        return result(
            "Copied \(UntrustedRenderer.defuse(name)) from the outbox to \(UntrustedRenderer.defuse(imported.path)). Proton Drive's app uploads it.",
            ["item": value(imported)]
        )
    }

    private func saveAttachment(_ arguments: [String: Value]) async throws -> CallTool.Result {
        guard let text = string(arguments["message_id"]), let id = MessageID(opaque: text) else {
            throw PosternError(.invalidArgument, "message_id is required: an id from search_messages.")
        }
        guard let index = int(arguments["index"]), index >= 1 else {
            throw PosternError(.invalidArgument, "index is required: the attachment number from get_message.")
        }
        guard !policy.isHidden(try await backend.displayName(ofRawMailbox: id.mailbox)) else {
            throw PosternError(.scopeHidden, "The user has hidden this mailbox from Postern.")
        }
        let file = try await backend.attachment(id, index: index)
        let name = Self.fileName(string(arguments["name"]) ?? file.filename)
        let folder = string(arguments["folder"]) ?? ""
        let path = folder.isEmpty ? name : folder.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/" + name
        let saved = try drive.write(file.data, to: path, numbered: true)
        return result(
            "Saved attachment \(index) as \(UntrustedRenderer.defuse(saved.path)) (\(file.data.count) bytes). Proton Drive's app uploads it.",
            ["item": value(saved), "sha256": .string(file.sha256)]
        )
    }

    private func move(_ arguments: [String: Value]) throws -> CallTool.Result {
        let path = try required(arguments, "path", "path names the file or folder to move.")
        let folder = string(arguments["to_folder"])
        let newName = string(arguments["new_name"])
        guard folder != nil || newName != nil else {
            throw PosternError(.invalidArgument, "Give to_folder, new_name or both.")
        }
        // An empty to_folder means the shared folder itself; the string helper drops it, so it is read here.
        let destination = folder ?? (arguments["to_folder"] == .string("") ? "" : nil)
        let moved = try drive.move(path, toFolder: destination, newName: newName)
        return result("Moved to \(UntrustedRenderer.defuse(moved.path)).", ["item": value(moved)])
    }

    // MARK: Trash

    private func trash(_ arguments: [String: Value]) async throws -> CallTool.Result {
        guard let desk else { throw PosternError(.policyDisabled, "drive_trash_files is not available here.") }
        guard case .array(let list)? = arguments["paths"] else {
            throw PosternError(.invalidArgument, "paths is a list of paths from drive_list_files or drive_search_files.")
        }
        let paths = Array(Set(list.compactMap { if case .string(let text) = $0 { text } else { nil } })).sorted()
        guard !paths.isEmpty, paths.count <= Self.maxTrashed else {
            throw PosternError(.invalidArgument, "Between 1 and \(Self.maxTrashed) paths per call.")
        }
        let entries = try drive.entries(paths)
        let items = entries.map { FileItem(path: $0.path, isFolder: $0.isFolder, size: $0.size, modified: $0.modified) }
        let request = FileDeletionRequest(tool: ToolID.driveTrashFiles.rawValue, client: client, folder: drive.rootName, items: items)
        switch await desk.reviewFileDeletion(request) {
        case .approved(let approved):
            let done = try drive.trash(approved)
            var text = "The user approved; \(done.count) item(s) moved to the Trash, where they can be put back."
            let missed = approved.paths.count - done.count
            if missed > 0 { text += " \(missed) could not be moved: they changed or left the folder since." }
            return result(text, [
                "summary": .string(text), "count": .int(done.count),
                "items": .array(done.map { .object(["untrusted_path": .string(UntrustedRenderer.defuse($0))]) }),
            ])
        case .rejected(let reason):
            throw PosternError(.approvalRejected, "The user refused this deletion" + (reason.map { ": \($0)" } ?? "."))
        case .notAuthenticated:
            throw PosternError(.approvalRejected, "The user did not confirm it was them, so nothing was deleted.")
        case .expired:
            throw PosternError(.approvalTimeout, "The user did not answer within two minutes, so nothing was deleted.")
        }
    }

    // MARK: Helpers

    /// A name a sender chose, made into one file name: no folder separator, no hidden or invisible character.
    static func fileName(_ suggested: String) -> String {
        let kept = suggested.unicodeScalars.map { scalar -> Character in
            if "/\\:".unicodeScalars.contains(scalar) { return "-" }
            let category = scalar.properties.generalCategory
            return category == .control || category == .format ? " " : Character(scalar)
        }
        var name = String(kept).trimmingCharacters(in: .whitespacesAndNewlines)
        while name.hasPrefix(".") { name.removeFirst() }
        return name.isEmpty ? "attachment" : String(name.prefix(150))
    }

    private func line(_ entry: DriveEntry) -> String {
        var parts = [entry.isFolder ? "folder" : "file"]
        if let size = entry.size { parts.append(Self.size(size)) }
        if let modified = entry.modified { parts.append(Self.day.string(from: modified)) }
        if entry.downloaded == false { parts.append("in the cloud only, downloaded when read") }
        return "\(entry.path) (\(parts.joined(separator: ", ")))"
    }

    private func value(_ entry: DriveEntry) -> Value {
        .object([
            "untrusted_path": .string(UntrustedRenderer.defuse(entry.path)), "folder": .bool(entry.isFolder),
            "size": entry.size.map(Value.int) ?? .null,
            "modified": entry.modified.map { .string(ISO8601DateFormatter().string(from: $0)) } ?? .null,
            "downloaded": entry.downloaded.map(Value.bool) ?? .null,
        ])
    }

    private static var day: DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    static func size(_ bytes: Int) -> String {
        if bytes < 1000 { return "\(bytes) bytes" }
        if bytes < 1_000_000 { return "\(bytes / 1000) KB" }
        return String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }

    private func result(_ text: String, _ structured: [String: Value]) -> CallTool.Result {
        CallTool.Result(
            content: [.text(text: text, annotations: nil, _meta: nil)],
            structuredContent: Optional<Value>.some(.object(structured)), isError: false
        )
    }

    private func required(_ arguments: [String: Value], _ key: String, _ message: String) throws -> String {
        guard let text = string(arguments[key]) else { throw PosternError(.invalidArgument, message) }
        return text
    }

    private func day(_ value: Value?, field: String) throws -> Date? {
        guard let text = string(value) else { return nil }
        guard let date = Self.day.date(from: text) else {
            throw PosternError(.invalidArgument, "\(field) must be a day written YYYY-MM-DD.")
        }
        return date
    }

    private func string(_ value: Value?) -> String? {
        if case .string(let text)? = value {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        return nil
    }

    private func bool(_ value: Value?) -> Bool? {
        if case .bool(let flag)? = value { return flag }
        return nil
    }

    private func int(_ value: Value?) -> Int? {
        switch value {
        case .int(let number)?: number
        case .double(let number)?: Int(number)
        default: nil
        }
    }
}

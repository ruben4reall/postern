import Foundation
import Logging
import MCP

/// An MCP transport fed by the relay's XPC messages. Each JSON-RPC message arrives as one `Data`.
public actor XPCTransport: Transport {
    public nonisolated let logger: Logger
    private nonisolated let sendHandler: @Sendable (Data) -> Void
    private let stream: AsyncThrowingStream<Data, any Swift.Error>
    private nonisolated let continuation: AsyncThrowingStream<Data, any Swift.Error>.Continuation

    public init(send: @escaping @Sendable (Data) -> Void) {
        self.sendHandler = send
        self.logger = Logger(label: "ch.rubencatalao.postern.transport")
        (stream, continuation) = AsyncThrowingStream.makeStream()
    }

    public func connect() async throws {}

    public func disconnect() async {
        continuation.finish()
    }

    public nonisolated func finish() {
        continuation.finish()
    }

    public func send(_ data: Data) async throws {
        sendHandler(data)
    }

    public func receive() -> AsyncThrowingStream<Data, any Swift.Error> {
        stream
    }

    /// A message from the client, as the relay received it on stdin. Nonisolated so messages keep the order in
    /// which XPC delivers them.
    public nonisolated func deliver(_ data: Data) {
        guard data.count <= Self.maxMessage else {
            // Dropped without a word, the request would leave the client waiting until its own time limit.
            if let answer = Self.refusal(of: data) { sendHandler(answer) }
            return
        }
        continuation.yield(data)
    }

    /// The error answer to a request too large to handle, or nil when it is a notification that expects none.
    static func refusal(of data: Data) -> Data? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let id = object["id"] else { return nil }
        let error: [String: Any] = [
            "jsonrpc": "2.0", "id": id,
            "error": ["code": -32600, "message": "This request is larger than Postern accepts (40 MB). Attach fewer or smaller files."],
        ]
        return try? JSONSerialization.data(withJSONObject: error)
    }

    /// No request is larger: inline files hold 10 MB, so 40 MB leaves room for base64 and the rest.
    public static let maxMessage = 40_000_000
}

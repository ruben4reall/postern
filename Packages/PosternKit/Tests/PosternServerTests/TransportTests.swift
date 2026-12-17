import Foundation
import Testing
@testable import PosternServer

struct TransportTests {
    /// A request too large to take still gets an answer, so the client does not wait until its own time limit.
    @Test func aRequestTooLargeIsAnsweredWithAnError() throws {
        let request = Data(#"{"jsonrpc":"2.0","id":42,"method":"tools/call","params":{}}"#.utf8)
        let answer = try #require(XPCTransport.refusal(of: request))
        let object = try #require(try JSONSerialization.jsonObject(with: answer) as? [String: Any])
        #expect(object["id"] as? Int == 42)
        #expect((object["error"] as? [String: Any])?["code"] as? Int == -32600)
    }

    @Test func aNotificationTooLargeGetsNoAnswer() {
        #expect(XPCTransport.refusal(of: Data(#"{"jsonrpc":"2.0","method":"notifications/cancelled"}"#.utf8)) == nil)
    }
}

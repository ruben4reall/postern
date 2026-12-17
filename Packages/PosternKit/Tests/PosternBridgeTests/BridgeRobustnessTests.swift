import Foundation
import Testing
@testable import PosternBridge

/// What Postern does when Bridge fails under it: a connection that breaks in the middle of a change, and a Bridge
/// that freezes. Both were seen on the real Mac.
@Suite(.serialized) struct BridgeRobustnessTests {
    let credentials = BridgeCredentials(username: "me@example.com", password: "bridge-password")

    private func client(for server: FakeIMAPServer) -> BridgeClient {
        let endpoint = BridgeEndpoint(imap: BridgePort(port: server.port, mode: .startTLS), smtp: BridgePort(port: 1, mode: .implicit))
        return BridgeClient(endpoint: endpoint, pin: server.certificate.pin, credentials: credentials)
    }

    /// A move into Trash replayed from a view Bridge has not updated yet erases the message for good. So when the
    /// connection breaks after the MOVE went out, Postern reports it and never sends it a second time.
    @Test func aChangeCutOffMidwayIsNeverReplayed() async throws {
        let store = FakeMailStore()
        store.add("<keep@x>", folder: "INBOX")
        let server = try FakeIMAPServer(behavior: .dropOnMove, store: store)
        try await server.start()
        let client = client(for: server)

        await #expect(throws: BridgeError.changeInterrupted) {
            try await client.withConnection { connection in
                let inbox = try await connection.mailbox(named: "INBOX")
                let trash = try await connection.mailbox(named: "Trash")
                _ = try await connection.select(inbox)
                let uids = try await connection.uidSearch(.all)
                return try await connection.move(uids: uids, to: trash)
            }
        }
        #expect(store.allCommands.filter { $0.hasPrefix("MOVE") }.count == 1)
        await client.shutdown()
        await server.stop()
    }

    /// A read has nothing to undo: after a broken connection it runs once more on a fresh one.
    @Test func aReadCutOffMidwayIsTriedAgain() async throws {
        let store = FakeMailStore()
        store.add("<read@x>", folder: "INBOX")
        let server = try FakeIMAPServer(store: store)
        try await server.start()
        let client = client(for: server)
        let attempts = Counter()

        let found = try await client.withConnection { connection in
            if await attempts.next() == 1 { throw BridgeError.unreachable }
            let inbox = try await connection.mailbox(named: "INBOX")
            _ = try await connection.examine(inbox)
            return try await connection.uidSearch(.all).count
        }
        #expect(found == 1)
        #expect(await attempts.value == 2)
        await client.shutdown()
        await server.stop()
    }

    /// Frozen Bridge: the login is taken and never answered. Postern says Bridge is stuck, and for a minute after
    /// it fails at once rather than leaving one more login waiting in Bridge with every call.
    @Test(.timeLimit(.minutes(1))) func aFrozenBridgeIsReportedAndLeftAlone() async throws {
        IMAPConnection.loginTimeout = .seconds(2)
        defer { IMAPConnection.loginTimeout = .seconds(30) }
        let store = FakeMailStore()
        let server = try FakeIMAPServer(behavior: .hangOnLogin, store: store)
        try await server.start()
        let client = client(for: server)

        await #expect(throws: BridgeError.stuck) {
            try await client.withConnection { try await $0.mailboxes(refresh: true) }
        }
        #expect(store.allCommands.filter { $0 == "LOGIN" }.count == 1, "a frozen Bridge must not get a second login")

        let start = ContinuousClock.now
        await #expect(throws: BridgeError.stuck) {
            try await client.withConnection { try await $0.mailboxes(refresh: true) }
        }
        #expect(ContinuousClock.now - start < .seconds(1))
        #expect(store.allCommands.filter { $0 == "LOGIN" }.count == 1)
        await client.shutdown()
        await server.stop()
    }

    /// Creations keep a pause between them, so Bridge can apply the label events of one before the next.
    @Test func mailboxesAreCreatedOneAtATimeWithAPause() async throws {
        let store = FakeMailStore()
        let server = try FakeIMAPServer(store: store)
        try await server.start()
        let client = client(for: server)

        let start = ContinuousClock.now
        try await client.withConnection { connection in
            _ = try await connection.create(path: ["Folders", "One"])
            _ = try await connection.create(path: ["Folders", "Two"])
        }
        #expect(ContinuousClock.now - start >= IMAPConnection.createSpacing)
        #expect(store.allCommands.filter { $0.hasPrefix("CREATE") }.count == 2)
        await client.shutdown()
        await server.stop()
    }

    @Test func onlyCommandsThatChangeMailAreMarked() {
        #expect(IMAPConnection.changesMail(.create(.init(Array("Folders/X".utf8)), [])))
        #expect(!IMAPConnection.changesMail(.examine(.init(Array("INBOX".utf8)))))
        #expect(!IMAPConnection.changesMail(.uidSearch(key: .all)))
    }
}

private actor Counter {
    private(set) var value = 0

    func next() -> Int {
        value += 1
        return value
    }
}

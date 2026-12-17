import Testing
@testable import PosternCore

/// The names apps go by, from the process that started the relay.
struct ClientNamesTests {
    @Test func claudeCodeAndClaudeDesktopAreToldApart() {
        #expect(ClientNames.label(forProcess: "claude") == "Claude Code")
        #expect(ClientNames.label(forProcess: "claude.exe") == "Claude Code")
        #expect(ClientNames.label(forProcess: "Claude") == "Claude Desktop")
        #expect(ClientNames.label(forProcess: "Claude.exe") == "Claude Desktop")
        #expect(ClientNames.label(forProcess: "disclaimer") == "Claude Desktop")
        #expect(ClientNames.label(forProcess: "Claude Helper") == "Claude Desktop")
    }

    @Test func otherAppsKeepTheirNames() {
        #expect(ClientNames.label(forProcess: "Cursor Helper (Plugin)") == "Cursor")
        #expect(ClientNames.label(forProcess: "Code Helper") == "VS Code")
        #expect(ClientNames.label(forProcess: "codex") == "Codex")
        #expect(ClientNames.label(forProcess: "some-tool") == "some-tool")
    }
}

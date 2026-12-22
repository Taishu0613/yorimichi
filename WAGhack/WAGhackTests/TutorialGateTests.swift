import Foundation
import Testing
@testable import WAGhack

@MainActor
struct TutorialGateTests {
    @Test func 初回案内は完了するまで表示し完了後の起動では表示しない() throws {
        let name = "TutorialGateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }

        let gate = TutorialGate(userDefaults: defaults)
        #expect(gate.isPresented)
        #expect(TutorialGate(userDefaults: defaults).isPresented)
        gate.markSeen()
        #expect(!gate.isPresented)
        #expect(!TutorialGate(userDefaults: defaults).isPresented)
    }

    @Test func 旧バージョンで既読なら更新後も表示しない() throws {
        let name = "TutorialGateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set("1.0.0", forKey: "tutorial.lastSeenVersion")
        #expect(!TutorialGate(userDefaults: defaults).isPresented)
    }
}

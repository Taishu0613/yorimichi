import Foundation
import Testing
@testable import WAGhack

@MainActor
struct BadgeNewTests {
    private func summary() -> ExplorationSummary {
        let town = ExplorationMunicipality(code: "14103", name: "横浜市西区", prefectureCode: "14",
                                           prefectureName: "神奈川県", isPrefecture: false)
        return ExplorationProgressCalculator().summarize(municipalities: [town], visitedCodes: [town.code])
    }

    @Test func 初回評価と旧版からの引継ぎに新着を付けない() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = BadgeStore(userDefaults: defaults)
        store.update(summary: summary(), completedShareCount: 1)
        #expect(store.status(for: .firstStep)?.isEarned == true)
        #expect(!store.hasNew)
        store.update(summary: summary(), completedShareCount: 5)
        #expect(store.isNew(.tripSharer))
        defaults.removeObject(forKey: "badges.unread")
        let restored = BadgeStore(userDefaults: defaults)
        restored.update(summary: summary(), completedShareCount: 5)
        #expect(!restored.hasNew)
    }

    @Test func バナー表示で消さず詳細ごとに既読を保存し昇格で再表示する() throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = BadgeStore(userDefaults: defaults)
        store.update(summary: summary())
        if let initial = store.pendingAnnouncement { store.markAnnounced(initial) }
        store.update(summary: summary(), completedShareCount: 1, hiddenGestureLevel: 1)
        let banner = try #require(store.pendingAnnouncement)
        store.markAnnounced(banner)
        #expect(store.isNew(.tripSharer))
        #expect(store.isNew(.hiddenGesture))
        store.markViewed(.tripSharer)
        let restored = BadgeStore(userDefaults: defaults)
        restored.update(summary: summary(), completedShareCount: 1, hiddenGestureLevel: 1)
        #expect(!restored.isNew(.tripSharer))
        #expect(restored.isNew(.hiddenGesture))
        #expect(restored.hasNew)
        restored.markViewed(.hiddenGesture)
        #expect(!restored.hasNew)
        restored.update(summary: summary(), completedShareCount: 5, hiddenGestureLevel: 1)
        #expect(restored.isNew(.tripSharer))
        #expect(restored.hasNew)
    }
}

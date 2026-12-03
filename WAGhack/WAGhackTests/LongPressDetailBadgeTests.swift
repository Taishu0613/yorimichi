import Foundation
import Testing
@testable import WAGhack

/// 長押しで浮かせた区域から詳細を開くともらえる「かくし技、みっけ！」(1.8.1)。
@MainActor
struct LongPressDetailBadgeTests {
    @Test func かくし技みっけは長押しから詳細を1回開くと獲得する() throws {
        let definition = try #require(BadgeCatalog.definition(for: .hiddenGesture))
        #expect(definition.tiers == [1])
        #expect(definition.category == .knowledge)
        #expect(definition.conditionText(1) == "地図で街を長押しして浮かせ、上へ払って詳しく見る")

        let summary = ExplorationSummary(prefectures: [], eligibleCodes: [])
        let reached = [0, 1, 3].map { count in
            BadgeRuleEvaluator()
                .evaluate(summary, longPressDetailOpenCount: count, definitions: [definition])
                .first?.reachedTierCount
        }
        #expect(reached == [0, 1, 1])
    }

    @Test func シェアの回数では獲得しない() throws {
        let definition = try #require(BadgeCatalog.definition(for: .hiddenGesture))
        let summary = ExplorationSummary(prefectures: [], eligibleCodes: [])
        let progress = BadgeRuleEvaluator().evaluate(summary, completedShareCount: 5, definitions: [definition]).first
        #expect(progress?.reachedTierCount == 0)
    }
}

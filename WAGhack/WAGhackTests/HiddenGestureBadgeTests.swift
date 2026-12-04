import Foundation
import Testing
@testable import WAGhack

/// 長押しの操作を見つけるともらえる「かくし技、みっけ！」(1.8.1 (2)で段階式に)。
@MainActor
struct HiddenGestureBadgeTests {
    @Test func 一回の長押しで降りた段から到達した段を求める() {
        #expect(HiddenGestureProgress.level(reaching: []) == 0)
        // 浮かせただけ(どの単位でも)はブロンズ。県で止めた・市まるごとで止めた・区から始めたも同じ。
        #expect(HiddenGestureProgress.level(reaching: [.municipality]) == 1)
        #expect(HiddenGestureProgress.level(reaching: [.prefecture]) == 1)
        #expect(HiddenGestureProgress.level(reaching: [.designatedCity, .municipality]) == 1)
        #expect(HiddenGestureProgress.level(reaching: [.prefecture, .designatedCity]) == 1)
        // 県 → 市区町村はシルバー、県 → 政令指定都市(東京23区) → 区はゴールド。
        #expect(HiddenGestureProgress.level(reaching: [.prefecture, .municipality]) == 2)
        #expect(HiddenGestureProgress.level(reaching: [.prefecture, .designatedCity, .municipality]) == 3)
    }

    @Test func ゴールドに届けば下の段も同時に獲得する() throws {
        let definition = try #require(BadgeCatalog.definition(for: .hiddenGesture))
        #expect(definition.tiers == [1, 2, 3])
        #expect(definition.category == .funFeatures)
        let summary = ExplorationSummary(prefectures: [], eligibleCodes: [])
        let reached = [0, 1, 2, 3].map { level in
            BadgeRuleEvaluator().evaluate(summary, hiddenGestureLevel: level, definitions: [definition]).first?.reachedTierCount
        }
        #expect(reached == [0, 1, 2, 3])
    }

    @Test func 一点八一の一で詳細を開いていればブロンズを引き継ぐ() {
        #expect(HiddenGestureProgress.effectiveLevel(storedLevel: 0, legacyDetailOpenCount: 0) == 0)
        #expect(HiddenGestureProgress.effectiveLevel(storedLevel: 0, legacyDetailOpenCount: 2) == 1)
        #expect(HiddenGestureProgress.effectiveLevel(storedLevel: 3, legacyDetailOpenCount: 2) == 3)
    }

    @Test func 旅のおすそわけと同じおもしろ機能のカテゴリ() throws {
        let sharer = try #require(BadgeCatalog.definition(for: .tripSharer))
        #expect(sharer.category == .funFeatures)
        #expect(BadgeCategory.funFeatures.name == "おもしろ機能")
        // 段の数は進み具合の数として見せない。
        let status = BadgeStatus(
            progress: BadgeProgress(definition: try #require(BadgeCatalog.definition(for: .hiddenGesture)), value: 1),
            achievement: nil
        )
        #expect(status.rank == .bronze)
        #expect(status.progressText == nil)
        #expect(status.headline == "県を浮かせたまま、市区町村まで降りてみよう")
    }
}

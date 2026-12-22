import Testing
@testable import WAGhack

@MainActor
struct BadgeRecommendationTests {
    private let arakawa = BadgeChecklistItem(code: "13118", name: "荒川区", prefectureCode: "13", prefectureName: "東京都", isVisited: false)

    @Test func 今いる県を優先し位置不明なら達成率の高い順() throws {
        let tokyo = try #require(BadgeCatalog.definition(for: .tokyo23))
        let collector = try #require(BadgeCatalog.definition(for: .footprintCollector))
        let area = BadgeStatus(progress: BadgeProgress(definition: tokyo, value: 2, checklist: [arakawa]), achievement: nil)
        let count = BadgeStatus(progress: BadgeProgress(definition: collector, value: 9), achievement: nil)
        let choices = [count, area]
        #expect(choices.recommendations(currentPrefectureCode: "13").first?.id == .tokyo23)
        #expect(choices.recommendations(currentPrefectureCode: nil).first?.id == .footprintCollector)
        #expect(choices.recommendations(currentPrefectureCode: "14").first?.id == .footprintCollector)
    }

    @Test func 山手線の最後の一区を実名で伝える() throws {
        let definition = try #require(BadgeCatalog.definition(for: .yamanoteWards))
        let progress = BadgeProgress(definition: definition, value: 8, checklist: [arakawa])
        let status = BadgeStatus(progress: progress, achievement: nil)
        #expect(status.recommendationText(currentPrefectureCode: "13").contains("荒川区"))
    }

    @Test func すでに達成した都市の残りの区を候補に含めない() throws {
        let definition = try #require(BadgeCatalog.definition(for: .threeCapitals))
        let group = BadgeChecklistGroup(name: "東京23区", items: [arakawa], isSatisfied: true)
        let progress = BadgeProgress(definition: definition, value: 1, groups: [group])
        let status = BadgeStatus(progress: progress, achievement: nil)
        #expect(!status.unvisitedTargetPrefectureCodes.contains("13"))
    }
}

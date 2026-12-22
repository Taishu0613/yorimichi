import Foundation
import Testing
@testable import WAGhack

@MainActor
struct RecordOrderTests {
    @Test func recordedDatesAndProgress() {
        func area(_ code: String, _ count: Int) -> PrefectureExploration {
            let towns = ["a", "b"].map {
                ExplorationMunicipality(code: $0, name: $0, prefectureCode: code, prefectureName: code, isPrefecture: false)
            }
            return PrefectureExploration(code: code, name: code, municipalities: towns,
                                         visitedCodes: Set(towns.prefix(count).map(\.code)), isExplicitlyVisited: true)
        }
        let areas = [area("47", 0), area("13", 2), area("01", 1)]
        let dates = RecordOrder.dates(places: [], prefectures: [VisitedPrefecture(code: "47", name: "沖縄県")])
        #expect(RecordOrder.recent.sorted(areas, lastVisit: dates).map(\.code) == ["47", "01", "13"])
        #expect(RecordOrder.highest.sorted(areas, lastVisit: dates).map(\.code) == ["13", "01", "47"])
        #expect(RecordOrder.lowest.sorted(areas, lastVisit: dates).map(\.code) == ["47", "01", "13"])
        #expect(RecordOrder.north.sorted(areas, lastVisit: dates).map(\.code) == ["01", "13", "47"])
    }

    @Test func regions() {
        for code in 1...47 {
            #expect(RecordRegion.region(String(format: "%02d", code)) != .all)
        }
        #expect(RecordRegion.region("14") == .kanto)
        #expect(RecordRegion.region("47") == .kyushu)
    }
}

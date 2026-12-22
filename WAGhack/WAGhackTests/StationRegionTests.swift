import Foundation
import Testing
@testable import WAGhack

@MainActor
struct StationRegionTests {
    @Test func 全県の配色を確かめる() {
        let palette = (1...47).map { StationRegion(String(format: "%02d", $0)) }
        #expect(Set(palette) == Set(StationRegion.allCases))
        #expect(StationRegion("01") == .hokkaido)
        #expect(StationRegion("13") == .east)
        #expect(StationRegion("23") == .tokai)
        #expect(StationRegion("26") == .west)
        #expect(StationRegion("37") == .shikoku)
        #expect(StationRegion("40") == .kyushu)
        #expect(StationRegion("47") == .okinawa)
    }

    @Test func 再測位しても直前の街が残り往復すると入れ替わる() throws {
        typealias Place = TravelAttributes.ContentState
        func town(_ code: String, _ name: String, from previous: Place?) -> Place {
            var value = Place(prefectureCode: String(code.prefix(2)), prefecture: "東京都", municipality: name,
                              updatedAt: .now, guide: .init(code: code, isRecorded: true, percentage: "100%",
                                                           highlight: "街", legend: "話"))
            value.keepSelection(from: previous)
            return value
        }
        var a = town("13101", "千代田区", from: nil)
        #expect(a.previousTown == nil && a.stationTint == nil)
        a.signStyle = .station
        let b = town("13102", "中央区", from: a)
        #expect(b.previousTown == "千代田区" && b.stationTint != nil)
        var repeatB = town("13102", "中央区", from: b)
        _ = repeatB.toggleLegend(for: "13102")
        let restored = try JSONDecoder().decode(Place.self, from: JSONEncoder().encode(repeatB))
        #expect(restored.previousTown == "千代田区")
        let back = town("13101", "千代田区", from: restored)
        #expect(back.previousTown == "中央区")
        #expect(back.guide?.showsLegend == false)
    }
}

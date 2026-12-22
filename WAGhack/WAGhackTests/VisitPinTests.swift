import SwiftData
import Testing
@testable import WAGhack

@MainActor
struct VisitPinTests {
    private func record(_ name: String, _ code: String) -> SavedPlace {
        let town = Municipality(
            code: code, prefectureName: "", municipalityName: name, prefectureKana: "", municipalityKana: "",
            isPrefecture: false, prefectureCode: String(code.prefix(2)), historyTrivia: "", famousThingsTrivia: ""
        )
        return SavedPlace(address: name, latitude: 0, longitude: 0, municipality: town)
    }

    @Test func 区境を隠すと市ごとに最新の記録を残し拡大で全件に戻す() {
        let places = [
            record("横浜市中区", "14104"), record("川崎市川崎区", "14131"), record("横浜市西区", "14103"),
            record("横浜市", "14100"), record("千代田区", "13101"), record("中央区", "13102"),
            record("鎌倉市", "14204"), SavedPlace(address: "旧記録", latitude: 0, longitude: 0)
        ]
        let cities: Set<String> = ["14/横浜市", "14/川崎市"]
        let pins = VisitPinPolicy.visible(places, selection: nil, collapsedCities: cities)
        #expect(pins.map(\.displayName) == ["横浜市中区", "川崎市川崎区", "千代田区", "中央区", "鎌倉市", "旧記録"])
        #expect(VisitPinPolicy.cityName(for: places[0], collapsedCities: cities) == "横浜市")
        let expanded = VisitPinPolicy.visible(places, selection: nil, collapsedCities: [])
        #expect(expanded.map(\.persistentModelID) == places.map(\.persistentModelID))
    }

    @Test func 選択した区は直近でなくても同じピンを残す() {
        let selected = record("横浜市西区", "14103")
        let pins = VisitPinPolicy.visible(
            [record("横浜市中区", "14104"), selected], selection: selected.persistentModelID, collapsedCities: ["14/横浜市"]
        )
        #expect(pins.count == 1)
        #expect(pins.first === selected)
    }
}

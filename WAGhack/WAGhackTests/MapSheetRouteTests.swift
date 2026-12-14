import Testing
@testable import WAGhack

@MainActor
struct MapSheetRouteTests {
    @Test func 東京の区は長押しのときだけ都と詳細の間に東京23区を挟む() {
        let ward = municipality("13101", "千代田区", "東京都")
        let tokyo = MapSheetRoute.prefecture(code: "13", name: "東京都")
        #expect(MapSheetRoute.municipalityDetailRoutes(ward) == [tokyo, .currentMunicipalityDetail(ward)])
        let routes = MapSheetRoute.longPressRoutes(for: ward, designatedCityCode: nil)
        #expect(routes == [tokyo, .tokyoSpecialWards, .currentMunicipalityDetail(ward)])
    }

    @Test func 政令市の区を長押しすると県から市の一覧を経て区の詳細を開く() {
        let ward = municipality("14101", "横浜市鶴見区", "神奈川県")
        let routes = MapSheetRoute.longPressRoutes(for: ward, designatedCityCode: "14100")
        #expect(routes == [
            .prefecture(code: "14", name: "神奈川県"),
            .designatedCityDetail(code: "14100"),
            .currentMunicipalityDetail(ward),
        ])
    }

    @Test func 通常の市を長押しした場合は都から直接詳細を開く() {
        let city = municipality("13201", "八王子市", "東京都")
        let routes = MapSheetRoute.longPressRoutes(for: city, designatedCityCode: nil)
        #expect(routes == [.prefecture(code: "13", name: "東京都"), .currentMunicipalityDetail(city)])
    }

    @Test func 記録したピンは都から直接保存済みの詳細を開く() {
        let ward = municipality("13101", "千代田区", "東京都")
        let place = SavedPlace(address: "東京都千代田区", latitude: 35.69, longitude: 139.75, municipality: ward)
        let routes = MapSheetRoute.expandedRoutes(for: place)
        #expect(routes == [.prefecture(code: "13", name: "東京都"), .municipalityDetail(place)])
        #expect(routes.last?.isPlaceDetail == true)
    }

    @Test func 自治体との関連がないピンでも保存済みの詳細を開く() {
        let place = SavedPlace(address: "東京都", latitude: 35.69, longitude: 139.75)
        #expect(MapSheetRoute.expandedRoutes(for: place) == [.municipalityDetail(place)])
    }

    private func municipality(_ code: String, _ name: String, _ prefecture: String) -> Municipality {
        Municipality(code: code, prefectureName: prefecture, municipalityName: name,
                     prefectureKana: "", municipalityKana: "", isPrefecture: false,
                     prefectureCode: String(code.prefix(2)), historyTrivia: "", famousThingsTrivia: "")
    }
}

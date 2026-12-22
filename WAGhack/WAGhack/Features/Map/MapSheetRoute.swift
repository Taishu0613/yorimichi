/// 展開シート内の遷移先。折りたたみ中の選択状態から、広げたときに積み直すための値。
enum MapSheetRoute: Hashable {
    /// 都道府県の市区町村の一覧。
    case prefecture(code: String, name: String)
    /// 東京23区の制覇率のページ(1.8.0 (32))。東京都の一覧の上に積む。
    case tokyoSpecialWards
    case municipalityDetail(SavedPlace)
    /// `showsLegend`は、ロック画面で都市伝説を読んでいた人をその続きへ案内するとき。
    case currentMunicipalityDetail(Municipality, showsLegend: Bool = false)
    /// 政令指定都市まるごとの詳細(区の一覧)。`code`は市そのものの行政区域コード(例: 名古屋市 23100)。
    case designatedCityDetail(code: String)
    case badgeCollection
    case badge(BadgeID)

    /// 選んだピン(記録した場所)の詳細か。
    var isPlaceDetail: Bool {
        if case .municipalityDetail = self { true } else { false }
    }

    /// バッジ図鑑・バッジの詳細か。地図と並べて見るものではないので、中段の高さを持たせない。
    var isBadge: Bool {
        switch self {
        case .badgeCollection, .badge: true
        default: false
        }
    }

    static func municipalityDetailRoutes(_ municipality: Municipality, showsLegend: Bool = false) -> [MapSheetRoute] {
        [
            .prefecture(code: municipality.prefectureCode, name: municipality.prefectureName),
            .currentMunicipalityDetail(municipality, showsLegend: showsLegend),
        ]
    }

    /// 長押しで区を開いたときだけ、戻る操作で市や東京23区の一覧を経由する。
    static func longPressRoutes(for municipality: Municipality, designatedCityCode: String?) -> [MapSheetRoute] {
        var routes = municipalityDetailRoutes(municipality)
        if let designatedCityCode {
            routes.insert(.designatedCityDetail(code: designatedCityCode), at: 1)
        } else if TokyoSpecialWards.contains(code: municipality.code) {
            routes.insert(.tokyoSpecialWards, at: 1)
        }
        return routes
    }

    static func expandedRoutes(for place: SavedPlace) -> [MapSheetRoute] {
        var routes: [MapSheetRoute] = []
        if let municipality = place.municipality {
            routes.append(.prefecture(code: municipality.prefectureCode, name: municipality.prefectureName))
        }
        routes.append(.municipalityDetail(place))
        return routes
    }
}

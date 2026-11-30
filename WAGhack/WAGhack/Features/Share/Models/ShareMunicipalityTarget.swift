import Foundation

/// 豆知識・初訪問のカードに描く市区町村。
///
/// 政令指定都市そのもの(名古屋市など)は境界データに市の形が無く区の形だけがあるので、区を集めた地図
/// (`SilhouetteMapStore.shareDesignatedCityMaps`)を使う。それ以外は市区町村単体の地図(`shareMunicipalityMaps`)。
/// どちらもメルカトル図法で作るので、本物の地図を下に敷ける。
struct ShareMunicipalityTarget: Hashable {
    /// 行政区域コード(5桁)。
    let code: String
    let name: String
    let prefectureName: String
    /// 政令指定都市そのもののときの区のコード。それ以外はnil。
    let wardCodes: Set<String>?

    init(code: String, name: String, prefectureName: String, wardCodes: Set<String>? = nil) {
        self.code = code
        self.name = name
        self.prefectureName = prefectureName
        self.wardCodes = wardCodes
    }

    /// 塗る区画のコード。カードの主役なので、訪問済みかどうかに関わらず全体を塗る(訪問済みかは文字の印で示す)。
    func highlightedCodes(in map: SilhouetteMap) -> Set<String> {
        Set(map.areas.map(\.code))
    }

    func map(in store: SilhouetteMapStore) -> SilhouetteMap? {
        if wardCodes != nil {
            return store.shareDesignatedCityMaps[code]
        }
        return store.shareMunicipalityMaps[code]
    }

    func loadMap(in store: SilhouetteMapStore) async {
        if let wardCodes {
            await store.loadShareDesignatedCityMapIfNeeded(cityCode: code, wardCodes: wardCodes)
        } else {
            await store.loadShareMunicipalityMapIfNeeded(code: code)
        }
    }

    /// 都道府県コード(行政区域コードの頭2桁)。
    var prefectureCode: String { String(code.prefix(2)) }

    /// 「ポリゴン内容」で選んだ形(1.8.0 (8)、(15)で3択)。県の地図(区画=市区町村)を使う。
    /// 県の地図では、政令指定都市は区に分けず1つの市として描く(1.8.0 (17)、`ShareLocationPrefectureMap`)。
    /// ただし選んだ街がその市の区なら、どの区か分かるようその市だけ区に分けて描く(ほかの政令指定都市はまとめたまま)。
    /// - 県の中の位置: 県の地図を描き、この街を塗って、塗りの重心にピンを立てる(小さな町でも場所が分かるように、1.8.0 (17))。
    ///   ほかの市区町村の線は`showsMunicipalityLines`(シェア画面の「市区町村の線」、初期値オフ、1.8.0 (19))のときだけ描く。
    ///   オフなら県の外形と、この街の塗りとピンだけ(`ShareCardShape.drawsOuterOutlineOnly`)。
    /// - 都道府県だけ: 県の地図の区画をすべて塗り、外形だけを描く(`ShareCardShape.drawsOuterOutlineOnly`)。
    /// 市区町村だけのとき・県の地図がまだ無いときはnil(その街だけの形で描く)。
    func locationShape(
        for mode: ShareCardShapeMode, showsMunicipalityLines: Bool = false, in store: SilhouetteMapStore
    ) -> ShareCardShape? {
        guard mode.usesPrefectureMap, let locationMap = store.shareLocationPrefectureMaps[prefectureCode] else { return nil }
        let map = locationMap.map(showingWardsOf: wardCityKey)
        switch mode {
        case .shapeOnly:
            return nil
        case .location:
            let filledCodes: Set<String> = [locationAreaCode]
            return ShareCardShape(
                map: map, filledCodes: filledCodes, outlineWidth: 0.4,
                placeholderSystemImage: "mappin.and.ellipse", isLocation: true,
                drawsOuterOutlineOnly: !showsMunicipalityLines,
                pin: map.centroid(of: filledCodes)
            )
        case .prefectureOnly:
            return ShareCardShape(
                map: map, filledCodes: Set(map.areas.map(\.code)), outlineWidth: 0.4,
                placeholderSystemImage: "map.fill", drawsOuterOutlineOnly: true
            )
        }
    }

    /// 県の地図でこの街を塗る区画のコード。政令指定都市そのものは区をまとめた市の区画(`DesignatedCity.key`)。
    var locationAreaCode: String {
        wardCodes == nil ? code : DesignatedCity.key(prefectureCode: prefectureCode, cityName: name)
    }

    /// この街が政令指定都市の区なら、その市の`DesignatedCity.key`(県の地図でその市だけ区に分けて描くため)。
    /// 東京都の特別区は名前に「市」が無いので対象外(`DesignatedCity.cityName(ofWard:)`)。
    var wardCityKey: String? {
        guard wardCodes == nil, let cityName = DesignatedCity.cityName(ofWard: name) else { return nil }
        return DesignatedCity.key(prefectureCode: prefectureCode, cityName: cityName)
    }

    func loadLocationMap(in store: SilhouetteMapStore) async {
        await store.loadShareLocationPrefectureMapIfNeeded(code: prefectureCode)
    }

    /// 本物の地図を撮り分けるときの名前。
    var snapshotID: String { "municipality-\(code)" }
}

import Foundation

/// シェア画面の「シェアするタイプ」(1.8.0 (11)。(15)までは「シェアする内容」)。シェアの使いみちは3つで、並びは多い順。
///
/// (10)までの「範囲(この街 / 愛知県 / 全国)」と「カード」「塗り」の切り替えを、使いみちごとにまとめ直した。
/// - 旅の写真: 旅先の街(または県)の名前を主役にした写真のカード。いちばん多い使い方。
/// - 県の制覇率: 都道府県(と政令指定都市)の中の市区町村(区)の塗りと制覇率。
/// - 全国の制覇率: 日本地図の塗りと全国の数。
/// 値はシェア画面を開いている間だけ持つ(覚えておかない。開いた場所で初めの内容を決めるため)。
nonisolated enum ShareCardPurpose: String, CaseIterable, Identifiable, Hashable {
    case trip
    case prefectureProgress
    case japanProgress

    var id: Self { self }

    var title: String {
        switch self {
        case .trip: "旅の写真"
        case .prefectureProgress: "県の制覇率"
        case .japanProgress: "全国の制覇率"
        }
    }

    /// 選べる内容。全国はいつでも選べる。旅の写真は街から開いたか、訪れた都道府県があるとき。
    /// 県の制覇率は訪れた都道府県・政令指定都市があるとき。
    static func available(hasTown: Bool, hasPrefectures: Bool, hasDesignatedCities: Bool) -> [ShareCardPurpose] {
        var purposes: [ShareCardPurpose] = []
        if hasTown || hasPrefectures { purposes.append(.trip) }
        if hasPrefectures || hasDesignatedCities { purposes.append(.prefectureProgress) }
        purposes.append(.japanProgress)
        return purposes
    }

    /// 開いたときの内容。街(図鑑・初訪問のお祝い)から開いたら旅の写真、都道府県・政令指定都市の画面からなら県の制覇率、
    /// 旅の記録・全国の節目の知らせからなら全国の制覇率(開いた画面で見ていたものと同じカードから始める)。
    static func initial(for entry: ShareCardSheetEntry) -> ShareCardPurpose {
        switch entry {
        case .town: .trip
        case .region(.japan): .japanProgress
        case .region(.prefecture), .region(.designatedCity): .prefectureProgress
        }
    }
}

/// 旅の写真で主役にする場所(街から開いたときだけ)。
///
/// 1.8.0 (16)までは写真の下の「〇〇市 / 〇〇県」の切り替えで選んだが、(17)で「ポリゴン内容」にまとめた
/// (「写真選択時の下の〇〇市と〇〇県の選択、ポリゴンの内容と統合できると思う」との声)。
/// 市区町村だけ・県の中の位置なら街のカード、都道府県だけなら県のカード(`init(shapeMode:)`)。
nonisolated enum ShareTripPlace: Hashable {
    /// その街の名前の写真カード(初訪問・みどころ・都市伝説・できること)。
    case town
    /// その県のカード(全国の都道府県を数え、地図はその県の外形だけ。1.8.0 (18))。
    case prefecture

    init(shapeMode: ShareCardShapeMode) {
        self = shapeMode == .prefectureOnly ? .prefecture : .town
    }
}

/// シェア画面で選んでいるもの(内容・場所・範囲)から、描くカード(`ShareCardSelection`)を決める(1.8.0 (11))。
///
/// 状態はシェア画面が持ち、ここは決め方だけを持つ(テストできるよう、集計ではなくコードの一覧を受け取る)。
struct ShareCardChoice: Hashable {
    var purpose: ShareCardPurpose
    /// 県の制覇率で選んだ都道府県・政令指定都市(旅の写真の県もここから県を取る)。nilなら初めの候補。
    var regionScope: ShareScope?
    var townKind: MunicipalityShareKind = .highlights
    var spot: ShareCardSpotChoice = .first
    var fill: ShareCardFill = .municipalities

    /// 「ポリゴン内容」を選べるか(1.8.0 (17))。街から開いた旅の写真だけ。県のカード(都道府県だけ)でも、街のカードに戻せるよう出す。
    /// 県・全国の制覇率のカードは、ポリゴンがもともと訪れた所を塗った地図なので選ばせない。
    func canChoosePolygonContent(hasTown: Bool) -> Bool {
        hasTown && purpose == .trip
    }

    /// - Parameters:
    ///   - shapeMode: 「ポリゴン内容」。街から開いた旅の写真で、街のカードか県のカードかを決める(`ShareTripPlace`)。
    ///   - townPrefectureCode: 街から開いたときのその街の都道府県コード。それ以外はnil。
    ///   - prefectureCodes: 選べる都道府県(制覇率の高い順)。
    ///   - designatedCityCodes: 選べる政令指定都市(制覇率の高い順)。
    func selection(
        shapeMode: ShareCardShapeMode = .defaultMode, townPrefectureCode: String?, prefectureCodes: [String], designatedCityCodes: [String]
    ) -> ShareCardSelection {
        var selection = ShareCardSelection(
            target: .region(.japan), townKind: townKind, spot: spot, fill: fill, prefectureFocus: .municipalities
        )
        switch purpose {
        case .trip:
            if townPrefectureCode != nil, ShareTripPlace(shapeMode: shapeMode) == .town {
                selection.target = .town
            } else if let code = tripPrefectureCode(townPrefectureCode: townPrefectureCode, prefectureCodes: prefectureCodes) {
                selection.target = .region(.prefecture(code: code))
                selection.prefectureFocus = .arrival
            }
        case .prefectureProgress:
            if let scope = progressScope(
                townPrefectureCode: townPrefectureCode, prefectureCodes: prefectureCodes, designatedCityCodes: designatedCityCodes
            ) {
                selection.target = .region(scope)
            }
        case .japanProgress:
            break
        }
        return selection
    }

    /// 県の制覇率で描く範囲。選んだもの、無ければ街のある県、無ければ候補の先頭(都道府県、次に政令指定都市)。
    func progressScope(townPrefectureCode: String?, prefectureCodes: [String], designatedCityCodes: [String]) -> ShareScope? {
        switch regionScope {
        case .prefecture(let code) where prefectureCodes.contains(code): return .prefecture(code: code)
        case .designatedCity(let code) where designatedCityCodes.contains(code): return .designatedCity(code: code)
        default: break
        }
        if let townPrefectureCode, prefectureCodes.contains(townPrefectureCode) { return .prefecture(code: townPrefectureCode) }
        if let code = prefectureCodes.first { return .prefecture(code: code) }
        return designatedCityCodes.first.map { .designatedCity(code: $0) }
    }

    /// 旅の写真の県。街から開いたらその街の県、それ以外は選んだ県(政令指定都市ならその市のある県)、無ければ候補の先頭。
    func tripPrefectureCode(townPrefectureCode: String?, prefectureCodes: [String]) -> String? {
        if let townPrefectureCode { return townPrefectureCode }
        switch regionScope {
        case .prefecture(let code) where prefectureCodes.contains(code): return code
        case .designatedCity(let code) where prefectureCodes.contains(String(code.prefix(2))): return String(code.prefix(2))
        default: return prefectureCodes.first
        }
    }
}

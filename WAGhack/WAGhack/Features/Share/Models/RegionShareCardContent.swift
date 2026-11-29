import Foundation

/// 都道府県・政令指定都市のシェア用カードに載せる数字と文言。
///
/// 都道府県は市区町村、政令指定都市は区を単位に数える。どちらも「区画を塗った地図＋制覇率」の同じ形のカードにするので、
/// 1つの型にまとめて単位の言葉(`unit`)だけを変える。
/// 1.8.0 (7)で、旅の写真の県のカード(`prefectureArrival`)も足した。「県の中の市区町村ではなく、その県に来たことを自慢したい」という声から。
/// 数えるのは全国の都道府県。(17)までは日本地図の都道府県を塗ってその県を強く示し、見出しを「〇〇県に来た！」にしたが、
/// (18)で「日本全国のポリゴンはやめて、その都道府県だけ」「にきた！という文字は不要」との声から、
/// その県の外形だけを塗り(県全体を塗る)、名前は県名だけにした。
/// 全国のカード(`ShareCardContent`)と同じく、ピン・座標・住所・訪問日時は持たせない(塗る区画のコードと件数だけ)。
struct RegionShareCardContent: Equatable {
    enum Kind: Equatable {
        /// 県内の市区町村を塗る。
        case prefecture
        /// 政令指定都市の区を塗る。
        case designatedCity
        /// 旅の写真で「都道府県だけ」を選んだときの県のカード。数えるのは全国の都道府県。
        /// 地図はその県だけで、県全体を塗って外形だけを描く(1.8.0 (18))。
        case prefectureArrival
    }

    let kind: Kind
    /// 都道府県コード(2桁)、または政令指定都市そのものの行政区域コード(5桁)。
    let code: String
    let name: String
    let visitedCount: Int
    let totalCount: Int
    let percentageText: String
    let fraction: Double
    /// 制覇率の称号(`ExplorationCount.achievementText`。「50%達成」「完全踏破」など)。
    let achievementText: String
    /// 次の節目までの残り(`ExplorationCount.nextGoalText`。「あと3市区町村で75%達成」など)。
    let nextGoalText: String
    /// 塗る区画の行政区域コード(都道府県は市区町村、政令指定都市は区)。県のカードはその県の区画すべて(県全体を塗る)。
    let visitedCodes: Set<String>
    /// 県のカードのとき、その県を訪れたか(都道府県単独の記録を含む)。共有する文に「(〇〇県も制覇)」を添えるかに使う。ほかはtrue。
    let isArrivalPrefectureVisited: Bool
    /// カードに入れる日付(作った日)。訪問日ではない。
    let dateText: String

    init(prefecture: PrefectureExploration, date: Date, calendar: Calendar = .current) {
        self.init(
            kind: .prefecture, code: prefecture.code, name: prefecture.name,
            progress: prefecture.progress, visitedCodes: prefecture.visitedCodes, date: date, calendar: calendar
        )
    }

    init(city: DesignatedCityExploration, date: Date, calendar: Calendar = .current) {
        self.init(
            kind: .designatedCity, code: city.code, name: city.name,
            progress: city.progress, visitedCodes: city.visitedWardCodes, date: date, calendar: calendar
        )
    }

    /// 旅の写真の県のカード。数は全国の都道府県の数(`summary.prefectureProgress`)。
    /// `areaCodes`はその県の地図の区画すべて(県全体を塗る、1.8.0 (18))。
    init(
        arrival prefecture: PrefectureExploration, summary: ExplorationSummary, areaCodes: Set<String>, date: Date,
        calendar: Calendar = .current
    ) {
        self.init(
            kind: .prefectureArrival, code: prefecture.code, name: prefecture.name,
            progress: summary.prefectureProgress, visitedCodes: areaCodes, isArrivalPrefectureVisited: prefecture.isVisited,
            date: date, calendar: calendar
        )
    }

    private init(
        kind: Kind, code: String, name: String, progress: ExplorationCount, visitedCodes: Set<String>,
        isArrivalPrefectureVisited: Bool = true, date: Date, calendar: Calendar
    ) {
        self.kind = kind
        self.code = code
        self.name = name
        visitedCount = progress.visited
        totalCount = progress.total
        percentageText = progress.percentageText
        fraction = progress.fraction
        achievementText = progress.achievementText
        nextGoalText = progress.nextGoalText(unit: kind.unit)
        self.visitedCodes = visitedCodes
        self.isArrivalPrefectureVisited = isArrivalPrefectureVisited
        dateText = ShareCardContent.dateText(for: date, calendar: calendar)
    }

    var unit: String { kind.unit }

    /// カードの見出し。
    var headline: String {
        switch kind {
        case .prefecture: "わたしの\(name)"
        case .designatedCity: "\(name)の区めぐり"
        // (17)までは「〇〇県に来た！」(訪れていない県は「次は〇〇へ」)。(18)で「にきた！という文字は不要」との声から県名だけにした。
        case .prefectureArrival: name
        }
    }

    /// 画像と一緒に共有する文。全国のカードと同じく、ハッシュタグとApp Storeのリンクを添える。
    var shareText: String {
        "\(shareHeadline)\n\(ShareCardContent.appStoreURL.absoluteString)"
    }

    private var shareHeadline: String {
        guard visitedCount > 0 else {
            // 都道府県単独の記録だけで市区町村が0件のときは、「0/54」と書かず旅のはじまりとして書く。
            return kind == .prefectureArrival
                ? "よりみちで都道府県めぐりをはじめました #よりみち"
                : "よりみちで\(name)の\(unit)めぐりをはじめました #よりみち"
        }
        switch kind {
        case .prefecture, .designatedCity:
            return "\(name)の\(visitedCount)/\(totalCount)\(unit)を訪れました(\(percentageText)) #よりみち"
        case .prefectureArrival:
            let mention = isArrivalPrefectureVisited ? "(\(name)も制覇)" : ""
            return "\(visitedCount)/\(totalCount)都道府県を訪れました\(mention) #よりみち"
        }
    }
}

private extension RegionShareCardContent.Kind {
    var unit: String {
        switch self {
        case .prefecture: "市区町村"
        case .designatedCity: "区"
        case .prefectureArrival: "都道府県"
        }
    }
}

/// 都道府県のカードの種類(1.8.0 (7))。県の制覇率(県内の市区町村を塗る)か、旅の写真の県のカード(全国の都道府県を数え、(18)から地図は県の外形だけ)。
/// シェア画面の選択(`ShareCardChoice`)から決まり、覚えておかない。
nonisolated enum PrefectureShareFocus: Hashable {
    case municipalities
    case arrival
}

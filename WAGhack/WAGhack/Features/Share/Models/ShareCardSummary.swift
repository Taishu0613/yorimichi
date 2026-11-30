import CoreGraphics
import Foundation

/// カードの中身の要約(1.8.0 (8)にステッカー用に作った)と、カードに描く形(`shape`)。
/// 1.8.0 (10)でステッカーは「位置を調整」に作り変えたので、今は形(写真の上の大きな街の形)と、中身の確かめ(テスト)に使う。
///
/// - `name`: 大きく載せる名前(「名古屋市」「愛知県」「わたしの日本地図」)。
/// - `label`: 小さな見出し(「初訪問」「みどころ」「制覇率」)。
/// - `stat`: 制覇率のカードの大きな数字(%)とn/N。ほかはnil。
/// - `shape`: その範囲だけの形(「県の中の位置」はシェア画面が`ShareCardModel.locationShape`で差し替える)。
/// - `topic`: 豆知識の本文。豆知識のときだけ。
/// - `firstVisitDateText`: 初訪問の「初めて訪れた日 yyyy.MM.dd」。確かな日が分かるときだけ。
struct ShareCardSummary {
    let name: String
    let label: String
    var stat: ShareCardKeyStat? = nil
    let shape: ShareCardShape
    var topic: TriviaShareCardContent? = nil
    var firstVisitDateText: String? = nil
}

/// 制覇率のカードの数字。「55.1%」を大きく、「38 / 69 市区町村」を下に1行。
struct ShareCardKeyStat: Equatable {
    let value: String
    let detail: String
}

/// 塗った形。境界データの本物の形(`SilhouetteMap`)で、訪れた区画を塗る。ピン・座標・住所は持たない。
struct ShareCardShape {
    /// 読み込めなかったときはnilで、アイコンを代わりに出す。
    let map: SilhouetteMap?
    let filledCodes: Set<String>
    /// 強く示す区画。今は使っていない(1.8.0 (17)までの県のカードで、日本地図の中のその県に使った)。
    var emphasizedCodes: Set<String> = []
    /// 区画の隙間を埋める縁取りの太さ。区画が細かい地図ほど細くする。
    let outlineWidth: CGFloat
    let placeholderSystemImage: String
    /// 一回り大きな範囲の中の位置を示す形か(塗っていない区画を薄く塗りつぶして描く)。
    var isLocation = false
    /// 区画の境の線を描かず、外形だけを描くか(「都道府県だけ」の県の形、1.8.0 (15)。(18)から県のカードも)。線画のときに使う。
    /// (19)から「県の中の位置」も、市区町村の線をオフ(初期値)にしたときは外形と街の塗り(とピン)だけにする。
    var drawsOuterOutlineOnly = false
    /// 立てるピンの先の位置(地図の0〜1の座標)。「県の中の位置」でその街の重心に立てる(1.8.0 (17))。nilなら立てない。
    var pin: CGPoint? = nil
}

extension ShareCardSubject {
    var summary: ShareCardSummary {
        switch self {
        case .japan(let content, let fill, let maps):
            return japanSummary(content, fill: fill, maps: maps)
        case .region(let content, let map):
            return regionSummary(content, map: map)
        case .firstVisit(let content, let map, let highlightedCodes):
            return ShareCardSummary(
                name: content.municipalityName,
                label: "初訪問",
                shape: ShareCardShape(map: map, filledCodes: highlightedCodes, outlineWidth: 1.2, placeholderSystemImage: "mappin.and.ellipse"),
                firstVisitDateText: content.firstVisitDate.map { "初めて訪れた日 \(FirstVisitShareCardContent.dateText(for: $0))" }
            )
        case .trivia(let content, let map, let highlightedCodes):
            return ShareCardSummary(
                name: content.municipalityName,
                label: content.title,
                shape: ShareCardShape(map: map, filledCodes: highlightedCodes, outlineWidth: 1.2, placeholderSystemImage: "mappin.and.ellipse"),
                topic: content
            )
        }
    }

    private func japanSummary(_ content: ShareCardContent, fill: ShareCardFill, maps: ShareCardMaps) -> ShareCardSummary {
        let stat: ShareCardKeyStat
        switch fill {
        case .municipalities:
            stat = ShareCardKeyStat(
                value: content.percentageText,
                detail: "\(content.visitedMunicipalityCount.formatted()) / \(content.totalMunicipalityCount.formatted()) 市区町村"
            )
        case .prefectures:
            let progress = ExplorationCount(visited: content.visitedPrefectureCount, total: content.totalPrefectureCount)
            stat = ShareCardKeyStat(
                value: progress.percentageText, detail: "\(content.visitedPrefectureCount) / \(content.totalPrefectureCount) 都道府県"
            )
        }
        return ShareCardSummary(
            name: "わたしの日本地図",
            label: "制覇率",
            stat: stat,
            shape: ShareCardShape(
                map: fill == .municipalities ? maps.municipalityMap : maps.prefectureMap,
                filledCodes: content.visitedCodes(for: fill), outlineWidth: 0.4, placeholderSystemImage: "map.fill"
            )
        )
    }

    private func regionSummary(_ content: RegionShareCardContent, map: SilhouetteMap?) -> ShareCardSummary {
        // 県のカード(旅の写真の「都道府県だけ」)も名前は県名だけ(1.8.0 (18)。(17)までは「愛知県に来た！」)。
        let isArrival = content.kind == .prefectureArrival
        return ShareCardSummary(
            name: content.name,
            label: "制覇率",
            stat: ShareCardKeyStat(
                value: content.percentageText,
                detail: "\(content.visitedCount.formatted()) / \(content.totalCount.formatted()) \(content.unit)"
            ),
            // 県のカードは県全体を塗り、中の市区町村の線を描かず外形だけにする(1.8.0 (18))。
            shape: ShareCardShape(
                map: map, filledCodes: content.visitedCodes, outlineWidth: 0.6,
                placeholderSystemImage: content.kind == .designatedCity ? "building.columns.fill" : "map.fill",
                drawsOuterOutlineOnly: isArrival
            )
        )
    }
}

extension SilhouetteMap {
    /// `codes`の区画のうち、いちばん大きい輪(島)の重心(0〜1の座標)。ピンを立てる所(1.8.0 (17))。区画が無ければnil。
    ///
    /// 離島まで混ぜて重心を取ると海の上に出ることがあるので、本体の輪だけで求める。
    /// 0〜1の座標は横と縦で縮尺が違うが、重心は拡大・縮小しても同じ点に写るので、そのまま求めてよい。
    func centroid(of codes: Set<String>) -> CGPoint? {
        let rings = areas.filter { codes.contains($0.code) }.flatMap(\.rings)
        let measured = rings.compactMap { ring -> (area: CGFloat, center: CGPoint)? in
            guard ring.count >= 3 else { return nil }
            var doubledArea: CGFloat = 0
            var x: CGFloat = 0
            var y: CGFloat = 0
            for (start, end) in zip(ring, ring.dropFirst() + [ring[0]]) {
                let cross = start.x * end.y - end.x * start.y
                doubledArea += cross
                x += (start.x + end.x) * cross
                y += (start.y + end.y) * cross
            }
            guard abs(doubledArea) > .ulpOfOne else { return nil }
            return (abs(doubledArea) / 2, CGPoint(x: x / (3 * doubledArea), y: y / (3 * doubledArea)))
        }
        return measured.max { $0.area < $1.area }?.center
    }
}

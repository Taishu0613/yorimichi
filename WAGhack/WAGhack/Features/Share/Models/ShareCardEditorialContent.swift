import Foundation

/// 縦書き・線の地図のレイアウト(1.8.0 (14)、`ShareCardArrangement.usesBox == false`)に載せるもの。
///
/// 箱のカードは種類ごとに中身の並びが違うが、この2つは「名前(大)・県名など(小)・数字と日付(小)・本文」の同じ並びにするので、
/// どの種類のカードも一度この形にそろえてから描く(`ShareCardEditorialCardView`)。載せる情報は箱のカードと同じで、本文は省略しない。
struct ShareCardEditorialContent: Equatable {
    /// 大きく載せる名前。市区町村名、スポットのカードはスポット名、地図のカードは県・政令市の名前。
    let name: String
    /// 名前に添える小さな行。ふだんは県名、スポットは「県名 市区町村名」、地図のカードは何を数えたか。
    let subtitle: String
    /// 小さく横書きで並べる数字・日付。豆知識(みどころ・都市伝説・スポット)は空(1.8.0 (19)で「訪問済み」の印をやめた)。
    let infoItems: [String]
    /// 本文(みどころ・都市伝説・スポット)。無い種類はnil。
    let body: Body?

    struct Body: Equatable {
        /// 本文の小さな見出し(「みどころ」「怪奇・都市伝説」)。スポットは名前がスポット名なので無し。
        let heading: String?
        /// スポットの「行うこと」。太字で本文の前に置く。
        let lead: String?
        let text: String?
        /// 都市伝説か(「※諸説あり」を添える)。
        let isLegend: Bool
    }
}

extension ShareCardSubject {
    /// 縦書き・線の地図に載せるもの。
    func editorialContent(calendar: Calendar = .current) -> ShareCardEditorialContent {
        switch self {
        case .firstVisit(let content, _, _):
            return ShareCardEditorialContent(
                name: content.municipalityName, subtitle: content.prefectureName,
                infoItems: Self.firstVisitInfo(content.info(calendar: calendar)), body: nil
            )
        case .trivia(let content, _, _):
            return Self.triviaContent(content)
        case .region(let content, _):
            let stat = summary.stat
            return ShareCardEditorialContent(
                name: content.name, subtitle: "\(content.unit)めぐり",
                infoItems: [stat.map { "制覇率 \($0.value)" }, stat?.detail, content.dateText].compactMap { $0 }, body: nil
            )
        case .japan(let content, _, _):
            let stat = summary.stat
            return ShareCardEditorialContent(
                name: "日本地図", subtitle: "わたしの",
                infoItems: [stat?.detail, stat?.value, content.dateText].compactMap { $0 }, body: nil
            )
        }
    }

    private static func firstVisitInfo(_ info: FirstVisitShareCardContent.Info) -> [String] {
        switch info {
        case .count(let scope, let count):
            ["\(scope) \(count.visited.formatted()) / \(count.total.formatted()) 市区町村", count.percentageText]
        case .date(let text, let isFirstVisit):
            isFirstVisit ? ["初めて訪れた日", text] : [text]
        }
    }

    private static func triviaContent(_ content: TriviaShareCardContent) -> ShareCardEditorialContent {
        // 訪問の印は載せない(1.8.0 (19)。「訪問済みというラベルはない方が良い」との声から)。名前の小さな行の県名だけを残す。
        switch content.topic {
        case .highlights(let text), .legend(let text):
            return ShareCardEditorialContent(
                name: content.municipalityName, subtitle: content.prefectureName, infoItems: [],
                body: .init(heading: content.title, lead: nil, text: text, isLegend: content.isLegend)
            )
        case .spot(let name, let action, let detail):
            let body = action == nil && detail == nil ? nil : ShareCardEditorialContent.Body(heading: nil, lead: action, text: detail, isLegend: false)
            // カスタムのスポット名が空なら(1.8.0 (18))、名前の所が空にならないよう、ほかの豆知識と同じく市区町村名を大きく載せる。
            guard !name.isEmpty else {
                return ShareCardEditorialContent(
                    name: content.municipalityName, subtitle: content.prefectureName, infoItems: [], body: body
                )
            }
            // スポットの名前はスポット名なので、どこの街かを小さな行に書く。
            let place = [content.prefectureName, content.municipalityName].filter { !$0.isEmpty }.joined(separator: " ")
            return ShareCardEditorialContent(name: name, subtitle: place, infoItems: [], body: body)
        }
    }
}

import Foundation

/// 初訪問のシェア用カードに載せるもの。「〇〇市」と、箱の中の情報(`infoLine`: 全国の踏破率・県内の踏破率・年月日)、
/// 共有する文に入れる全国で訪れた市区町村の数。
///
/// 初めて訪れた日(`firstVisitDate`)は、確かな日が分かるときだけ渡す(1.8.0 (8))。訪問記録(`SavedPlace.savedAt`)は
/// 訪れ直すたびに書き換わるため、初訪問の日としては使えない。分かるのは記録した直後(初訪問のお祝い)だけ。
/// 年月日を選んだとき、初めて訪れた日が分からなければシェアする日(`shareDate`)を載せる(1.8.0 (12)。旅の記念の日付として)。
struct FirstVisitShareCardContent: Hashable {
    /// 箱に載せる数(全国・県内)。
    struct Count: Hashable {
        let visited: Int
        let total: Int
        let percentageText: String

        init(_ progress: ExplorationCount) {
            visited = progress.visited
            total = progress.total
            percentageText = progress.percentageText
        }
    }

    /// 箱の中に載せる情報を、選んだもの(`infoLine`)と分かっていることから決めたもの。
    enum Info: Equatable {
        /// 「全国」「愛知県」で訪れた市区町村の数。
        case count(scope: String, Count)
        /// 日付。`isFirstVisit`なら初めて訪れた日、そうでなければシェアする日。
        case date(text: String, isFirstVisit: Bool)
    }

    let municipalityName: String
    let prefectureName: String
    let visitedMunicipalityCount: Int
    let totalMunicipalityCount: Int
    let percentageText: String
    let firstVisitDate: Date?
    /// その街のある都道府県で訪れた市区町村の数。分からないときはnilで、県内を選んでも全国を載せる。
    let prefectureCount: Count?
    /// シェアする日(カードを作った日)。年月日を選び、初めて訪れた日が分からないときに載せる。
    let shareDate: Date
    let infoLine: ShareCardInfoLine

    init(
        municipalityName: String, prefectureName: String, progress: ExplorationCount, firstVisitDate: Date? = nil,
        prefectureProgress: ExplorationCount? = nil, shareDate: Date = .now, infoLine: ShareCardInfoLine = .defaultLine
    ) {
        self.municipalityName = municipalityName
        self.prefectureName = prefectureName
        visitedMunicipalityCount = progress.visited
        totalMunicipalityCount = progress.total
        percentageText = progress.percentageText
        self.firstVisitDate = firstVisitDate
        prefectureCount = prefectureProgress.map { Count($0) }
        self.shareDate = shareDate
        self.infoLine = infoLine
    }

    private var nationwideCount: Count {
        Count(ExplorationCount(visited: visitedMunicipalityCount, total: totalMunicipalityCount))
    }

    /// 箱の中に載せる情報。県内の数が分からなければ全国にする。
    func info(calendar: Calendar = .current) -> Info {
        switch infoLine {
        case .nationwide:
            return .count(scope: "全国", nationwideCount)
        case .prefecture:
            guard let prefectureCount, !prefectureName.isEmpty else { return .count(scope: "全国", nationwideCount) }
            return .count(scope: prefectureName, prefectureCount)
        case .date:
            let date = firstVisitDate ?? shareDate
            return .date(text: ShareCardContent.dateText(for: date, calendar: calendar), isFirstVisit: firstVisitDate != nil)
        }
    }

    /// カードに載せる日付(「2026.11.28」)。端末の暦や言語によらず西暦で書く。
    static func dateText(for date: Date, timeZone: TimeZone = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy.MM.dd"
        return formatter.string(from: date)
    }

    /// 小さい箱(1.8.0 (10))で名前の下に1行にまとめる記録。「愛知県 · 全国 124/1,918 (6.5%)」「愛知県 12/54 (22.2%)」
    /// 「愛知県 · 2026年11月28日」。標準の箱と同じ情報を載せる。県内の数のときは県名が重なるので頭の県名を省く。
    /// 「初訪問」は書かない(1.8.0 (12)。初訪問のカードに初訪問の札は要らない、との声から)。
    func compactSummaryText(calendar: Calendar = .current) -> String {
        var parts: [String] = []
        let resolved = info(calendar: calendar)
        switch resolved {
        case .count(let scope, let count):
            if !prefectureName.isEmpty, scope != prefectureName { parts.append(prefectureName) }
            parts.append("\(scope) \(count.visited.formatted())/\(count.total.formatted()) (\(count.percentageText))")
        case .date(let text, _):
            if !prefectureName.isEmpty { parts.append(prefectureName) }
            parts.append(text)
        }
        return parts.joined(separator: " · ")
    }

    /// 画像と一緒に共有する文。
    var shareText: String {
        let headline = visitedMunicipalityCount > 0
            ? "\(municipalityName)に初訪問！ これで全国\(visitedMunicipalityCount)市区町村 #よりみち"
            : "\(municipalityName)に初訪問！ #よりみち"
        return "\(headline)\n\(ShareCardContent.appStoreURL.absoluteString)"
    }
}

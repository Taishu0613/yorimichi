import Foundation

nonisolated enum TravelDetailLink {
    /// 開く街と、都市伝説を読んでいる途中だったか。
    struct Destination: Hashable, Sendable {
        let code: String
        var showsLegend = false
    }

    private static let highlights = "yorimichi-travel://municipality/"
    private static let legend = "yorimichi-travel://legend/"
    /// 旅行モードの始め方を見せるリンク。App Storeのアプリ内イベントに登録するので、公開後は変えない。
    static let trip = "yorimichi-travel://trip"

    /// 未記録の街でも読み物の続きを読めるようにする。記録に誘うか詳細を開くかはアプリ側で決める。
    static func url(for guide: TravelAttributes.Guide?) -> URL? {
        guard let guide, isValidCode(guide.code) else { return nil }
        let showsLegend = guide.showsLegend && guide.legend != nil
        return URL(string: (showsLegend ? legend : highlights) + guide.code)
    }

    /// クエリ・追加パス・エスケープ表現を許さないため、デコード前の文字列を照合する。
    /// 外部からも開けるので、街が実在するか、訪問済みかどうかは遷移先でマスタと保存データから確認する。
    static func destination(from url: URL) -> Destination? {
        let raw = url.absoluteString
        for (prefix, showsLegend) in [(highlights, false), (legend, true)] where raw.hasPrefix(prefix) {
            let code = String(raw.dropFirst(prefix.count))
            return isValidCode(code) ? Destination(code: code, showsLegend: showsLegend) : nil
        }
        return nil
    }

    /// 地図を開いて「旅行を開始」を案内するリンクか。外部からも開けるので、旅行を勝手に始めることはしない。
    static func opensTrip(_ url: URL) -> Bool {
        url.absoluteString == trip
    }

    private static func isValidCode(_ code: String) -> Bool {
        code.utf8.count == 5 && code.utf8.allSatisfy { (48...57).contains($0) }
    }
}

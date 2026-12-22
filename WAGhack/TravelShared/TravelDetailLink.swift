import Foundation

nonisolated enum TravelDetailLink {
    private static let prefix = "yorimichi-travel://municipality/"

    static func url(for guide: TravelAttributes.Guide?) -> URL? {
        guard let guide, guide.isRecorded, isValidCode(guide.code) else { return nil }
        return URL(string: prefix + guide.code)
    }

    /// クエリ・追加パス・エスケープ表現を許さないため、デコード前の文字列を照合する。
    /// 外部からも開けるので、訪問済みかどうかは遷移先で保存データから再確認する。
    static func code(from url: URL) -> String? {
        let raw = url.absoluteString
        guard raw.hasPrefix(prefix) else { return nil }
        let code = String(raw.dropFirst(prefix.count))
        guard isValidCode(code) else { return nil }
        return code
    }

    private static func isValidCode(_ code: String) -> Bool {
        code.utf8.count == 5 && code.utf8.allSatisfy { (48...57).contains($0) }
    }
}

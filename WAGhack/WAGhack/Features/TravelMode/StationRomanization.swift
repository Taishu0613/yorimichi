import Foundation

/// 市区町村マスタの読みから駅名標用のローマ字を作る。自治体ごとの公式英語名ではない。
nonisolated enum StationRomanization {
    // 「ひろしまし」「しずおかし」など、最初の「し」が市の境目とは限らない。
    private static let cityReadings = [
        "さっぽろし", "せんだいし", "さいたまし", "ちばし", "よこはまし", "かわさきし",
        "さがみはらし", "にいがたし", "しずおかし", "はままつし", "なごやし", "きょうとし",
        "おおさかし", "さかいし", "こうべし", "おかやまし", "ひろしまし", "きたきゅうしゅうし",
        "ふくおかし", "くまもとし"
    ]

    static func name(_ municipality: String, kana: String?) -> String? {
        guard let reading = kana?.trimmingCharacters(in: .whitespacesAndNewlines), !reading.isEmpty else { return nil }
        if municipality.hasSuffix("区"), municipality.contains("市"),
           let city = cityReadings.first(where: { reading.hasPrefix($0) }),
           let cityName = part(city, suffix: "し"),
           let wardName = part(String(reading.dropFirst(city.count)), suffix: "く") {
            return cityName + " " + wardName
        }
        let suffix: String = switch municipality.last {
        case "市": "し"
        case "区": "く"
        case "町": reading.hasSuffix("まち") ? "まち" : "ちょう"
        case "村": reading.hasSuffix("そん") ? "そん" : "むら"
        default: ""
        }
        return part(reading, suffix: suffix)
    }

    private static func part(_ reading: String, suffix: String) -> String? {
        var formatted = reading
        if !suffix.isEmpty, reading.hasSuffix(suffix), reading.count > suffix.count {
            formatted = String(reading.dropLast(suffix.count)) + "-" + suffix
        }
        // 駅名標のヘボン式では「づ」「ぢ」を「zu」「ji」と書く。標準の変換は「dzu」「dji」になる。
        formatted = formatted.replacingOccurrences(of: "づ", with: "ず").replacingOccurrences(of: "ぢ", with: "じ")
        guard let latin = formatted.applyingTransform(.toLatin, reverse: false), !latin.isEmpty else { return nil }
        // 「みょ」「にゅ」には、元のかなへ戻すための記号が入ることがある。
        let text = latin.replacingOccurrences(of: "i~y", with: "y")
            .replacingOccurrences(of: "n'n", with: "nn")
            .replacingOccurrences(of: "ou", with: "ō")
            .replacingOccurrences(of: "oo", with: "ō")
            .replacingOccurrences(of: "uu", with: "ū")
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

import Foundation

/// 写真の説明などにある地名から、その街の写真とみなせるかを決める規則。
///
/// 「弁天島」のような名前は全国にあり、スポット名だけで検索すると別の県の写真を拾う。一方で、地名を書いていない
/// 正しい写真も多い。そのため、別の場所の地名があるものだけを外し、地名の無い写真は後回しにして残す。
nonisolated enum WikimediaPhotoArea {
    /// 地名の確かさ。小さいほど先に使う。
    enum Match: Int {
        case municipality
        case prefecture
        /// 地名が書かれていない。
        case unknown
    }

    /// `searchableText`はファイル名・説明・カテゴリをつなげて小文字にしたもの。別の場所の写真ならnil。
    static func match(in searchableText: String, prefectureName: String, municipalityName: String) -> Match? {
        if searchableText.contains(municipalityName) { return .municipality }
        // 「Mie」「Nara」は別の単語の一部に現れるため、ローマ字は単語として一致するときだけ認める。
        let words = Set(searchableText.folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter }.map(String.init))
        // 「東京都」の中の「京都」を京都府と取り違えない。
        let japanese = prefectureName == "京都府" ? searchableText.replacingOccurrences(of: "東京都", with: "") : searchableText
        if japanese.contains(shortName(of: prefectureName)) || romanizedPrefectures[prefectureName].map({ words.contains($0) }) == true {
            return namesMunicipality(in: searchableText, after: prefectureName) ? nil : .prefecture
        }
        let namesOtherPrefecture = romanizedPrefectures.contains { searchableText.contains($0.key) || words.contains($0.value) }
        return namesOtherPrefecture ? nil : .unknown
    }

    /// 「弁天島 (稚内市)」のように、記事の題名の括弧書きが別の市区町村・都道府県を指すか。
    static func namesOtherPlace(articleTitle: String, prefectureName: String, municipalityName: String) -> Bool {
        guard let match = articleTitle.firstMatch(of: /[(（]([^)）]+)[)）]$/) else { return false }
        let place = String(match.1)
        // 政令指定都市は区ごとに扱うので、「千葉市」は「千葉市中央区」と同じ場所とみなす。
        return "都道府県市区町村".contains(place.suffix(1)) && !(prefectureName + municipalityName).contains(place)
    }

    /// 「千葉県九十九里町」のように、都道府県名のすぐ後に市区町村名が続くか。その街の名前が無いことを確かめた後に使う。
    private static func namesMunicipality(in text: String, after prefectureName: String) -> Bool {
        text.ranges(of: prefectureName).contains { range in
            let following = text[range.upperBound...].prefix(10).prefix { $0.isLetter }
            guard let end = following.firstIndex(where: { "市区町村".contains($0) }), end != following.startIndex else { return false }
            // 「京都府内の町並み」のような文は地名ではない。
            return !following[..<end].contains("の")
        }
    }

    /// 「神奈川県」→「神奈川」。「北海道」はそのまま使う。
    private static func shortName(of prefectureName: String) -> String {
        prefectureName == "北海道" ? prefectureName : String(prefectureName.dropLast())
    }

    private static let romanizedPrefectures: [String: String] = [
        "北海道": "hokkaido", "青森県": "aomori", "岩手県": "iwate", "宮城県": "miyagi", "秋田県": "akita", "山形県": "yamagata",
        "福島県": "fukushima", "茨城県": "ibaraki", "栃木県": "tochigi", "群馬県": "gunma", "埼玉県": "saitama", "千葉県": "chiba",
        "東京都": "tokyo", "神奈川県": "kanagawa", "新潟県": "niigata", "富山県": "toyama", "石川県": "ishikawa", "福井県": "fukui",
        "山梨県": "yamanashi", "長野県": "nagano", "岐阜県": "gifu", "静岡県": "shizuoka", "愛知県": "aichi", "三重県": "mie",
        "滋賀県": "shiga", "京都府": "kyoto", "大阪府": "osaka", "兵庫県": "hyogo", "奈良県": "nara", "和歌山県": "wakayama",
        "鳥取県": "tottori", "島根県": "shimane", "岡山県": "okayama", "広島県": "hiroshima", "山口県": "yamaguchi", "徳島県": "tokushima",
        "香川県": "kagawa", "愛媛県": "ehime", "高知県": "kochi", "福岡県": "fukuoka", "佐賀県": "saga", "長崎県": "nagasaki",
        "熊本県": "kumamoto", "大分県": "oita", "宮崎県": "miyazaki", "鹿児島県": "kagoshima", "沖縄県": "okinawa",
    ]
}

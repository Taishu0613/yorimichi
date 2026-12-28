import Foundation

/// 写真の説明などに、その街か都道府県の名前があるかを見る規則。
///
/// 「弁天島」のような名前は全国にあり、スポット名だけでCommonsを検索すると別の県の写真を拾う。
/// 地名の無い写真は、同じ名前の別の場所と区別できないため使わない。
nonisolated enum WikimediaPhotoArea {
    /// `searchableText`はファイル名・説明・カテゴリをつなげて小文字にしたもの。
    static func isMentioned(in searchableText: String, prefectureName: String, municipalityName: String) -> Bool {
        if searchableText.contains(municipalityName) { return true }
        // 「東京都」の中の「京都」を京都府と取り違えない。
        let japanese = prefectureName == "京都府" ? searchableText.replacingOccurrences(of: "東京都", with: "") : searchableText
        if japanese.contains(shortName(of: prefectureName)) { return true }
        guard let romanized = romanizedPrefectures[prefectureName] else { return false }
        // 「Mie」「Nara」は別の単語の一部に現れるため、単語として一致するときだけ認める。
        let words = searchableText.folding(options: .diacriticInsensitive, locale: nil).split { !$0.isLetter }
        return words.contains { $0 == romanized }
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

import AppIntents

/// ショートカットの保存値はマスタと同じ2桁の都道府県コード。略称でも尋ねられるようにする。
nonisolated enum VisitPrefecture: String, AppEnum {
    case hokkaido = "01"
    case aomori = "02"
    case iwate = "03"
    case miyagi = "04"
    case akita = "05"
    case yamagata = "06"
    case fukushima = "07"
    case ibaraki = "08"
    case tochigi = "09"
    case gunma = "10"
    case saitama = "11"
    case chiba = "12"
    case tokyo = "13"
    case kanagawa = "14"
    case niigata = "15"
    case toyama = "16"
    case ishikawa = "17"
    case fukui = "18"
    case yamanashi = "19"
    case nagano = "20"
    case gifu = "21"
    case shizuoka = "22"
    case aichi = "23"
    case mie = "24"
    case shiga = "25"
    case kyoto = "26"
    case osaka = "27"
    case hyogo = "28"
    case nara = "29"
    case wakayama = "30"
    case tottori = "31"
    case shimane = "32"
    case okayama = "33"
    case hiroshima = "34"
    case yamaguchi = "35"
    case tokushima = "36"
    case kagawa = "37"
    case ehime = "38"
    case kochi = "39"
    case fukuoka = "40"
    case saga = "41"
    case nagasaki = "42"
    case kumamoto = "43"
    case oita = "44"
    case miyazaki = "45"
    case kagoshima = "46"
    case okinawa = "47"

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "都道府県"
    static let caseDisplayRepresentations: [VisitPrefecture: DisplayRepresentation] = [
        .hokkaido: "北海道",
        .aomori: .init(title: "青森県", synonyms: ["青森"]),
        .iwate: .init(title: "岩手県", synonyms: ["岩手"]),
        .miyagi: .init(title: "宮城県", synonyms: ["宮城"]),
        .akita: .init(title: "秋田県", synonyms: ["秋田"]),
        .yamagata: .init(title: "山形県", synonyms: ["山形"]),
        .fukushima: .init(title: "福島県", synonyms: ["福島"]),
        .ibaraki: .init(title: "茨城県", synonyms: ["茨城"]),
        .tochigi: .init(title: "栃木県", synonyms: ["栃木"]),
        .gunma: .init(title: "群馬県", synonyms: ["群馬"]),
        .saitama: .init(title: "埼玉県", synonyms: ["埼玉"]),
        .chiba: .init(title: "千葉県", synonyms: ["千葉"]),
        .tokyo: .init(title: "東京都", synonyms: ["東京"]),
        .kanagawa: .init(title: "神奈川県", synonyms: ["神奈川"]),
        .niigata: .init(title: "新潟県", synonyms: ["新潟"]),
        .toyama: .init(title: "富山県", synonyms: ["富山"]),
        .ishikawa: .init(title: "石川県", synonyms: ["石川"]),
        .fukui: .init(title: "福井県", synonyms: ["福井"]),
        .yamanashi: .init(title: "山梨県", synonyms: ["山梨"]),
        .nagano: .init(title: "長野県", synonyms: ["長野"]),
        .gifu: .init(title: "岐阜県", synonyms: ["岐阜"]),
        .shizuoka: .init(title: "静岡県", synonyms: ["静岡"]),
        .aichi: .init(title: "愛知県", synonyms: ["愛知"]),
        .mie: .init(title: "三重県", synonyms: ["三重"]),
        .shiga: .init(title: "滋賀県", synonyms: ["滋賀"]),
        .kyoto: .init(title: "京都府", synonyms: ["京都"]),
        .osaka: .init(title: "大阪府", synonyms: ["大阪"]),
        .hyogo: .init(title: "兵庫県", synonyms: ["兵庫"]),
        .nara: .init(title: "奈良県", synonyms: ["奈良"]),
        .wakayama: .init(title: "和歌山県", synonyms: ["和歌山"]),
        .tottori: .init(title: "鳥取県", synonyms: ["鳥取"]),
        .shimane: .init(title: "島根県", synonyms: ["島根"]),
        .okayama: .init(title: "岡山県", synonyms: ["岡山"]),
        .hiroshima: .init(title: "広島県", synonyms: ["広島"]),
        .yamaguchi: .init(title: "山口県", synonyms: ["山口"]),
        .tokushima: .init(title: "徳島県", synonyms: ["徳島"]),
        .kagawa: .init(title: "香川県", synonyms: ["香川"]),
        .ehime: .init(title: "愛媛県", synonyms: ["愛媛"]),
        .kochi: .init(title: "高知県", synonyms: ["高知"]),
        .fukuoka: .init(title: "福岡県", synonyms: ["福岡"]),
        .saga: .init(title: "佐賀県", synonyms: ["佐賀"]),
        .nagasaki: .init(title: "長崎県", synonyms: ["長崎"]),
        .kumamoto: .init(title: "熊本県", synonyms: ["熊本"]),
        .oita: .init(title: "大分県", synonyms: ["大分"]),
        .miyazaki: .init(title: "宮崎県", synonyms: ["宮崎"]),
        .kagoshima: .init(title: "鹿児島県", synonyms: ["鹿児島"]),
        .okinawa: .init(title: "沖縄県", synonyms: ["沖縄"]),
    ]
}

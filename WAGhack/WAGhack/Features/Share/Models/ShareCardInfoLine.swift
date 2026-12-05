import Foundation

/// 旅の写真(初訪問のカード)の箱に載せる情報(1.8.0 (12))。シェア画面の「文章」のチップのすぐ下の小さなセグメントで選ぶ。
///
/// 「全国の踏破率だけでなく、県内の踏破率や年月日に切り替えたい」との声から。最後に選んだものを覚えておく(`storageKey`)。
/// 値はUserDefaultsに残るので`rawValue`は変えないこと。県の制覇率・全国の制覇率のカードは数字そのものが主役なので使わない。
nonisolated enum ShareCardInfoLine: String, CaseIterable, Identifiable, Hashable {
    /// 全国で訪れた市区町村の数と割合。
    case nationwide
    /// その街のある都道府県で訪れた市区町村の数と割合。
    case prefecture
    /// 初めて訪れた日(分かるとき)か、シェアする日。
    case date

    var id: Self { self }

    var title: String {
        switch self {
        case .nationwide: "全国の踏破率"
        case .prefecture: "県内の踏破率"
        case .date: "年月日"
        }
    }

    static let storageKey = "shareCardInfoLine"
    /// 初めてシェアするときの情報。旅先の県の中でどれだけ回ったかが、旅の写真にいちばん合うため。
    static let defaultLine: ShareCardInfoLine = .prefecture
}

import SwiftUI

/// 旅の記録を地図の横に並べるかと、並べるときの欄の幅。
///
/// iPhone Duoを開いたときの内側の画面と、iPadの横向きで並べる。どちらも横の幅が広い(regular)うえに
/// 横長なので、シートで地図の下半分を覆うより、地図と記録を同時に見られる方が使いやすい。
/// 縦長の画面(iPadの縦向きなど)と、幅の狭い画面(iPhone、iPhone Duoを閉じた外側の画面、
/// iPadのSplit View)は、これまでどおり地図の上にシートを出す。
/// 端末の種類ではなく画面の広さで決める(Appleの案内どおり。iPhone Duoには専用の種類が無い)。
nonisolated enum MapSidePanelLayout {
    /// 欄を並べたあとに地図に残す最低限の幅。これより狭くなるなら並べずにシートにする。
    static let minimumMapWidth: CGFloat = 400
    static let minimumPanelWidth: CGFloat = 320
    static let maximumPanelWidth: CGFloat = 400
    /// 画面の幅に対する欄の幅の割合。iPhone Duoの内側(横向き)で地図が6割ほど残る。
    static let panelWidthRatio: CGFloat = 0.38

    /// 横の幅がregularのときに並べる欄の幅。縦長、または並べると地図が狭くなりすぎる広さならnil(シートにする)。
    /// 画面の広さだけで決まるので、キーボードの出入りのように高さだけが少し変わっても値は変わらない。
    static func panelWidth(forContainer size: CGSize) -> CGFloat? {
        guard size.width >= size.height else { return nil }
        let width = min(maximumPanelWidth, max(minimumPanelWidth, (size.width * panelWidthRatio).rounded()))
        return size.width - width >= minimumMapWidth ? width : nil
    }

    static func usesSidePanel(horizontalSizeClass: UserInterfaceSizeClass?, panelWidth: CGFloat?) -> Bool {
        horizontalSizeClass == .regular && panelWidth != nil
    }
}

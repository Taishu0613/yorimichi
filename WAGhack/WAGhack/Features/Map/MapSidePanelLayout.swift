import OSLog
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
    /// 半分折ったときに折り目の右へ残す地図の最低限の幅。地図は右端の状態バーの列の下まで描かれるので、
    /// 測った幅(セーフエリアの内側)より見た目は広い。iPhone Duoの内側では、測った幅が約370ptになる
    /// (シミュレータ、画面951pt・右のセーフエリア84pt・折り目40pt)。
    static let minimumFoldedMapWidth: CGFloat = 300
    /// 画面の幅に対する欄の幅の割合。iPhone Duoの内側(横向き)で地図が6割ほど残る。
    static let panelWidthRatio: CGFloat = 0.38

    /// 欄の幅と、欄と地図の間に空ける折り目の幅。
    struct Geometry: Equatable, Sendable {
        var panelWidth: CGFloat
        /// iPhone Duoを半分折ったときの折り目(縦)の幅。折り目が無ければ0。
        var foldWidth: CGFloat = 0
    }

    /// 横の幅がregularのときに並べる欄の大きさ。縦長、または並べると地図が狭くなりすぎる広さならnil(シートにする)。
    /// 画面の広さだけで決まるので、キーボードの出入りのように高さだけが少し変わっても値は変わらない。
    /// - Parameter fold: 画面を左右に分ける折り目の横の範囲(この画面の座標)。iPhone Duoを本のように半分折ったときだけある。
    ///   あれば欄を折り目の左にちょうど収め、地図を折り目の右に置く(AppleのメモやメールのSplit Viewと同じ分け方)。
    ///   どちらかが狭くなりすぎる位置の折り目なら、折り目の無いときと同じ幅にする。
    static func geometry(forContainer size: CGSize, fold: ClosedRange<CGFloat>? = nil) -> Geometry? {
        guard size.width >= size.height else { return nil }
        if let fold {
            let panelWidth = fold.lowerBound.rounded(.down)
            if panelWidth >= minimumPanelWidth, size.width - fold.upperBound >= minimumFoldedMapWidth {
                return Geometry(panelWidth: panelWidth, foldWidth: (fold.upperBound - panelWidth).rounded(.up))
            }
        }
        let width = min(maximumPanelWidth, max(minimumPanelWidth, (size.width * panelWidthRatio).rounded()))
        return size.width - width >= minimumMapWidth ? Geometry(panelWidth: width) : nil
    }

    static func usesSidePanel(horizontalSizeClass: UserInterfaceSizeClass?, geometry: Geometry?) -> Bool {
        horizontalSizeClass == .regular && geometry != nil
    }

    /// 画面を左右に分ける折り目(iPhone Duoを本のように半分折ったときのヒンジ)の横の範囲。無ければnil。
    /// 折り目はiOS 27.1からの`ReservedRegion`(division)で知らせられる。開き切ったときは無効になり、返ってこない。
    /// 上下に分ける折り目(ノートパソコンのような折り方)は縦長の画面なので、欄は使わない(シートのまま)。
    static func verticalFold(in proxy: GeometryProxy) -> ClosedRange<CGFloat>? {
        #if compiler(>=6.4)
        if #available(iOS 27.1, *) {
            let size = proxy.size
            #if DEBUG
            // シミュレータで折り目が届いているかを確かめるための記録(Console.appで「Duo」カテゴリを見る)。
            let all = proxy.reservedRegions(kind: .division, options: .includeInactive, layoutDirectionBehavior: .fixed)
            log.debug("division \(all.count): \(all.map { "\($0.frame) active=\($0.isActive)" }.joined(separator: ", ")) in \(size.width)x\(size.height)")
            #endif
            return proxy.reservedRegions(kind: .division, layoutDirectionBehavior: .fixed)
                .lazy
                .filter(\.isActive)
                .map(\.frame)
                .first { $0.height >= size.height / 2 && $0.width < size.width / 2 }
                .map { max(0, $0.minX)...min(size.width, $0.maxX) }
        }
        #endif
        return nil
    }

    #if DEBUG
    private static let log = Logger(subsystem: "com.wakasugi.yorimichi", category: "Duo")
    #endif
}

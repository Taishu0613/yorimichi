import CoreGraphics
import SwiftUI

/// 写真を敷いたカードで、箱(ポリゴン「大きく」ならポリゴンと箱のまとまり)を寄せる7つの位置(1.8.0 (11))。
///
/// (10)の「位置を調整」(別の画面で指で動かす)をやめ、プレビューをタップした所に一番近い位置へ寄せる形にした。
/// カードを3×3に分け、真ん中の段は左右も「真ん中」、上の段の中央は「上」、下の段の中央は「下」とする。
nonisolated enum ShareCardPlacement: String, CaseIterable, Hashable {
    case topLeading
    case top
    case topTrailing
    case center
    case bottomLeading
    case bottom
    case bottomTrailing

    /// 初めの位置。(10)までと同じく、上にポリゴン・下に箱の並びを下に寄せる。
    static let defaultPlacement: ShareCardPlacement = .bottom

    /// 四隅か。四隅のときは箱を少し小さめの幅にして角に寄せる(`ShareCardPhotoComposition.cornerWidthRatio`)。
    var isCorner: Bool {
        switch self {
        case .topLeading, .topTrailing, .bottomLeading, .bottomTrailing: true
        case .top, .center, .bottom: false
        }
    }

    var alignment: Alignment {
        switch self {
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .center: .center
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }

    /// 動画のステッカーをピンチで大きさを変えるときの基準の点(寄せた角・辺を動かさない)。
    var unitPoint: UnitPoint {
        switch self {
        case .topLeading: .topLeading
        case .top: .top
        case .topTrailing: .topTrailing
        case .center: .center
        case .bottomLeading: .bottomLeading
        case .bottom: .bottom
        case .bottomTrailing: .bottomTrailing
        }
    }

    /// まとまりの中で、箱とポリゴンを左右どちらに揃えるか。
    var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .topLeading, .bottomLeading: .leading
        case .top, .center, .bottom: .center
        case .topTrailing, .bottomTrailing: .trailing
        }
    }

    /// タップした所(カードの幅・高さに対する割合。左上が0、右下が1)に一番近い位置。
    static func nearest(toUnitPoint point: CGPoint) -> ShareCardPlacement {
        let column = point.x < 1.0 / 3 ? 0 : (point.x > 2.0 / 3 ? 2 : 1)
        let row = point.y < 1.0 / 3 ? 0 : (point.y > 2.0 / 3 ? 2 : 1)
        switch (row, column) {
        case (1, _): return .center
        case (0, 0): return .topLeading
        case (0, 1): return .top
        case (0, _): return .topTrailing
        case (_, 0): return .bottomLeading
        case (_, 1): return .bottom
        default: return .bottomTrailing
        }
    }

    /// `size`のまとまりをこの位置に寄せたときの枠。`area`はまとまりを並べる範囲(カードから余白を除いた所)。
    func frame(of size: CGSize, in area: CGRect) -> CGRect {
        let x: CGFloat
        switch horizontalAlignment {
        case .leading: x = area.minX
        case .trailing: x = area.maxX - size.width
        default: x = area.midX - size.width / 2
        }
        let y: CGFloat
        switch self {
        case .topLeading, .top, .topTrailing: y = area.minY
        case .center: y = area.midY - size.height / 2
        case .bottomLeading, .bottom, .bottomTrailing: y = area.maxY - size.height
        }
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }
}

/// 写真を敷いたカードの、まとまりの位置とポリゴンの大きさ(1.8.0 (11))。
///
/// - タップ: 7つの位置(`placement`)のどれかに寄せ、指で動かした分(`offset`)は0に戻す。
/// - ドラッグ: 寄せた位置からのずれ(`offset`、カードのpt)。離したとき7つの位置の近くなら吸い付く(`snapped(groupFrame:in:cardSize:)`)。
/// - ピンチ: ポリゴン「大きく」のときのポリゴンの大きさ(`polygonScale`)。動画のステッカーでは、まとまり全体の大きさ(`contentScale`、1.8.0 (14))。
/// シェア画面を開いている間だけ持ち、内容・範囲・ポリゴンの種類を変えたら初めの位置に戻す。
nonisolated struct ShareCardPosition: Hashable {
    var placement: ShareCardPlacement = .defaultPlacement
    var offset: CGSize = .zero
    var polygonScale: CGFloat = 1
    /// 動画のステッカーの大きさ(まとまり全体に掛ける倍率)。写真のカードでは1のまま。
    var contentScale: CGFloat = 1

    static let initial = ShareCardPosition()

    /// レイアウトごとの初めの位置(縦書きは名前を右上に置く)。
    static func initial(for arrangement: ShareCardArrangement) -> ShareCardPosition {
        ShareCardPosition(placement: arrangement.defaultPlacement)
    }

    static let polygonScaleRange: ClosedRange<CGFloat> = 0.6...1.4
    static let contentScaleRange: ClosedRange<CGFloat> = 0.5...1.6
    /// 離したときに吸い付く近さ(カードの幅に対する割合)。
    static let snapDistanceRatio: CGFloat = 0.08
    /// ドラッグ中に真ん中の線へ吸い付き、ガイド線を出す近さ(pt)。
    static let guideTolerance: CGFloat = 4

    /// タップした所に寄せる。ポリゴンの大きさはそのまま。
    func placed(at placement: ShareCardPlacement) -> ShareCardPosition {
        ShareCardPosition(placement: placement, offset: .zero, polygonScale: polygonScale, contentScale: contentScale)
    }

    /// 動画のステッカーのピンチ。範囲に収める。
    func contentScaled(by magnification: CGFloat, from start: CGFloat) -> ShareCardPosition {
        var scaled = self
        scaled.contentScale = min(max(start * magnification, Self.contentScaleRange.lowerBound), Self.contentScaleRange.upperBound)
        return scaled
    }

    func scaled(by magnification: CGFloat, from start: CGFloat) -> ShareCardPosition {
        var scaled = self
        scaled.polygonScale = min(max(start * magnification, Self.polygonScaleRange.lowerBound), Self.polygonScaleRange.upperBound)
        return scaled
    }

    /// ドラッグを離したとき。まとまりの今の枠(`groupFrame`、ずらした後)の真ん中が、7つの位置のどれかに寄せたときの真ん中から
    /// カード幅の8%以内なら、その位置に吸い付く。どこにも近くなければ、まとまりの真ん中がカードの外に出ない範囲でそのまま置く。
    func snapped(groupFrame: CGRect, in area: CGRect, cardSize: CGSize) -> ShareCardPosition {
        let limit = cardSize.width * Self.snapDistanceRatio
        let nearest = ShareCardPlacement.allCases
            .map { ($0, Self.distance($0.frame(of: groupFrame.size, in: area).center, groupFrame.center)) }
            .min { $0.1 < $1.1 }
        if let nearest, nearest.1 <= limit {
            return placed(at: nearest.0)
        }
        var kept = self
        let center = groupFrame.center
        kept.offset.width += min(max(center.x, 0), cardSize.width) - center.x
        kept.offset.height += min(max(center.y, 0), cardSize.height) - center.y
        return kept
    }

    /// ドラッグ中、まとまりの真ん中がカードの真ん中の線に近ければ線に合わせる。合わせた線(縦・横)も返す(ガイド線を出すため)。
    static func alignedToCenterLines(
        offset: CGSize, groupFrameWithoutOffset frame: CGRect, cardSize: CGSize
    ) -> (offset: CGSize, guides: ShareCardGuides) {
        var aligned = offset
        var guides = ShareCardGuides()
        let dx = cardSize.width / 2 - (frame.midX + offset.width)
        if abs(dx) <= guideTolerance {
            aligned.width += dx
            guides.vertical = true
        }
        let dy = cardSize.height / 2 - (frame.midY + offset.height)
        if abs(dy) <= guideTolerance {
            aligned.height += dy
            guides.horizontal = true
        }
        return (aligned, guides)
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }
}

/// ドラッグ中に出す、カードの真ん中の細いガイド線。
nonisolated struct ShareCardGuides: Hashable {
    var vertical = false
    var horizontal = false

    var isVisible: Bool { vertical || horizontal }
}

/// アプリ名「よりみち」を置く角(1.8.0 (10)、(11)で左下を足した)。いつもカードの角に、端から小さな余白だけあけて置く。
nonisolated enum ShareCardLogoCorner: Hashable, CaseIterable {
    case bottomTrailing
    case topTrailing
    case bottomLeading

    var alignment: Alignment {
        switch self {
        case .bottomTrailing: .bottomTrailing
        case .topTrailing: .topTrailing
        case .bottomLeading: .bottomLeading
        }
    }

    /// ふだんは右下。箱が右下のアプリ名に重なるときは右上、右上も重なるときは左下にする。
    /// 3つとも重なる(とても大きな箱)ときは右下のまま。
    static func corner(avoiding boxFrame: CGRect?, logoFrame: (ShareCardLogoCorner) -> CGRect) -> ShareCardLogoCorner {
        guard let boxFrame else { return .bottomTrailing }
        return allCases.first { !boxFrame.intersects(logoFrame($0)) } ?? .bottomTrailing
    }
}

extension CGRect {
    nonisolated var center: CGPoint { CGPoint(x: midX, y: midY) }
}

import CoreLocation
import SwiftUI

/// 地図を長押しして浮かせた区域。指を離すまで地図の上に重ねて描く(`MapLiftedAreaOverlay`)。
///
/// 浮かせたまま上へスワイプすると、その区域の詳細(市区町村ページなら市区町村、全国ページなら都道府県の一覧)を開く。
/// ピンを出していなくても、地図の区域から直接詳細へ行けるようにするための操作。
struct LiftedArea {
    let area: PressedAreaName
    /// 浮かせたときのページ。指を離すまでにページが変わっても、浮かせた区域の単位で詳細を開く。
    let page: MapProgressPage
    let isVisited: Bool
    /// 区域の形を、浮かせた瞬間の地図のビューの座標(pt)に写したもの。浮かせている間は地図を動かさないので、作り直さない。
    let outline: Path
    /// 長押しが成立した位置(地図のビューの座標)。形はここを中心に少し大きくし、名前の吹き出しもここに出す。
    let pressLocation: CGPoint
}

/// 浮かせた区域を上へスワイプしたときの判定と、指に合わせて形を動かす量。
nonisolated enum MapAreaLiftSwipe {
    /// 詳細を開くのに必要な、上方向への移動量(pt)。指を少しずらしただけでは開かないよう、親指で軽く払う程度にする。
    static let openDistance: CGFloat = 60
    /// 形が指に付いていく割合。指より少し遅れて動かし、引っ張っている手応えを出す。
    private static let followRatio: CGFloat = 0.5
    /// 形を動かす上限(pt)。大きく払っても形が画面の上へ飛んでいかないようにする。
    private static let maximumLift: CGFloat = 80
    /// 下へ動かしたときに形が付いていく上限(pt)。下は開く方向ではないので、ほとんど動かさない。
    private static let maximumSink: CGFloat = 8

    /// 指を離した時点の移動量で、詳細を開くか。上へ`openDistance`以上、かつ横より縦に大きく動かしたときだけ開く
    /// (斜めや横に払ったときは、地図を見ていたい操作とみなして開かない)。
    static func opensDetail(after translation: CGSize) -> Bool {
        let upward = -translation.height
        return upward >= openDistance && upward > abs(translation.width)
    }

    /// 浮かせた形を縦に動かす量(pt、上が負)。
    static func liftOffset(for translation: CGSize) -> CGFloat {
        let offset = translation.height * followRatio
        return min(max(offset, -maximumLift), maximumSink)
    }
}

/// 区域の形を、地図のビューの座標の`Path`にする。
nonisolated enum LiftedAreaOutline {
    /// 島ごとの外周と穴をそれぞれ閉じた線にする。穴(飛び地)を抜くため、塗るときは偶奇規則(`eoFill`)にすること。
    /// `project`で写せない点(地図の座標系に入らない点)は飛ばす。
    static func path(
        for polygons: [BoundaryPolygon], project: (CLLocationCoordinate2D) -> CGPoint?
    ) -> Path {
        var path = Path()
        for polygon in polygons {
            for ring in [polygon.exterior] + polygon.holes {
                let points = ring.compactMap(project)
                guard points.count >= 3 else { continue }
                path.addLines(points)
                path.closeSubpath()
            }
        }
        return path
    }
}

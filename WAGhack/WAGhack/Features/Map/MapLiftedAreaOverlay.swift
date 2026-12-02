import Observation
import SwiftUI

/// 地図を長押しして浮かせた区域と、浮かせてからの指の移動量を持つ。
///
/// `@State`で`MapScreen`に直接持たせないのは、移動量が指の動きに合わせて毎フレーム変わるため。
/// 地図画面の本体で読むと、そのたびに地図全体が描き直されて重くなる。移動量は重ねて描くビュー
/// (`MapLiftedAreaOverlay`)だけが読み、地図画面は浮かせているかどうか(`liftedArea`)だけを読む。
@MainActor
@Observable
final class MapAreaLiftController {
    /// 浮かせている区域。nilなら浮かせていない。
    private(set) var liftedArea: LiftedArea?
    /// 浮かせた位置からの指の移動量(pt)。
    private(set) var translation: CGSize = .zero

    func lift(_ area: LiftedArea) {
        translation = .zero
        liftedArea = area
    }

    func move(by translation: CGSize) {
        guard liftedArea != nil else { return }
        self.translation = translation
    }

    /// 浮かせた区域を下ろし、下ろした区域を返す。浮かせていなければnil。
    @discardableResult
    func drop() -> LiftedArea? {
        let area = liftedArea
        liftedArea = nil
        translation = .zero
        return area
    }
}

/// 長押しで浮かせた区域を、地図の上に重ねて描く。地図と同じ大きさで重ねること(形は地図のビューの座標で持っている)。
///
/// 区域の形を少し大きくして影を落とし、名前の吹き出しと一緒に指の上下に付いていかせる。
/// 地図のポリゴン(`MapPolygon`)には影も拡大も付けられないため、SwiftUIの図形として地図の上に描く。
struct MapLiftedAreaOverlay: View {
    let controller: MapAreaLiftController

    var body: some View {
        if let liftedArea = controller.liftedArea {
            LiftedAreaPiece(liftedArea: liftedArea, translation: controller.translation)
                // 区域が変わったら(続けて別の場所を長押ししたら)、浮かせる動きを最初からやり直す。
                .id(liftedArea.area.code)
                .transition(.opacity)
        }
    }
}

private struct LiftedAreaPiece: View {
    let liftedArea: LiftedArea
    let translation: CGSize

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 出した直後はfalseにしておき、onAppearでtrueにして「持ち上がる」動きを見せる。
    @State private var isRaised = false

    /// 浮かせたときの拡大率。1.04では浮いたと気づきにくかったため、ひと回り大きくした(2026-12)。
    private static let raisedScale: CGFloat = 1.08

    private var scale: CGFloat {
        isRaised && !reduceMotion ? Self.raisedScale : 1
    }

    private var isReadyToOpen: Bool {
        MapAreaLiftSwipe.opensDetail(after: translation)
    }

    var body: some View {
        let pressLocation = liftedArea.pressLocation
        OutlineShape(path: liftedArea.outline)
            // 飛び地(穴)は塗らない。
            .fill(Color.teal.opacity(isRaised ? 0.45 : 0.2), style: FillStyle(eoFill: true))
            .overlay {
                OutlineShape(path: liftedArea.outline)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            .shadow(color: .black.opacity(isRaised ? 0.3 : 0), radius: 12, y: 8)
            // 押した位置を中心に大きくする。形は地図全体の座標で持っているので、左上を基準に拡大してから押した位置へずらし戻す。
            .scaleEffect(scale, anchor: .topLeading)
            .offset(x: pressLocation.x * (1 - scale), y: pressLocation.y * (1 - scale))
            // 吹き出しは下端の点が押した位置に来るように置く。図形の大きさを変えないようoverlayで重ねる。
            .overlay(alignment: .topLeading) {
                MapAreaNameCallout(
                    name: liftedArea.area.name,
                    isVisited: liftedArea.isVisited,
                    swipeHint: isReadyToOpen ? .release : .swipeUp
                )
                .fixedSize()
                .alignmentGuide(.leading) { $0.width / 2 }
                .alignmentGuide(.top) { $0.height }
                .offset(x: pressLocation.x, y: pressLocation.y)
            }
            .offset(y: reduceMotion ? 0 : MapAreaLiftSwipe.liftOffset(for: translation))
            .animation(.snappy(duration: 0.2), value: isReadyToOpen)
            // 指を離せば開く所まで来たことを、指でも分かるようにする。
            .sensoryFeedback(.selection, trigger: isReadyToOpen) { _, isReady in isReady }
            // 眺めるだけのもの。指を離した後の地図の操作を妨げない。
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(.spring(duration: 0.25, bounce: 0.3)) {
                    isRaised = true
                }
            }
    }
}

/// 地図のビューの座標で作った`Path`をそのまま描く図形。
private struct OutlineShape: Shape {
    let path: Path

    func path(in rect: CGRect) -> Path {
        path
    }
}

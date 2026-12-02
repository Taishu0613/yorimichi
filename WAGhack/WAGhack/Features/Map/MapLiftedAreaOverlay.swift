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
    /// 下ろした形が元の場所へ戻りきるまでの時間。戻りきったら重ねて描くのをやめる。
    static let returnDuration: Duration = .milliseconds(250)

    /// 浮かせている区域。nilなら浮かせていない。
    private(set) var liftedArea: LiftedArea?
    /// 浮かせた位置からの指の移動量(pt)。
    private(set) var translation: CGSize = .zero
    /// 下ろして元の場所へ戻している最中の区域。戻りきるまでの間だけ、重ねて描くビューが読む。
    private(set) var returningArea: LiftedArea?
    private var returnTask: Task<Void, Never>?

    func lift(_ area: LiftedArea) {
        returnTask?.cancel()
        returningArea = nil
        translation = .zero
        liftedArea = area
    }

    func move(by translation: CGSize) {
        guard liftedArea != nil else { return }
        self.translation = translation
    }

    /// 浮かせた区域を下ろし、下ろした区域を返す。浮かせていなければnil。
    /// - Parameter returnsToPlace: trueなら、画面の中央へ運んだ形を元の場所へ戻してから消す。
    ///   falseなら(詳細を開くときなど)その場で消す。
    @discardableResult
    func drop(returnsToPlace: Bool) -> LiftedArea? {
        let area = liftedArea
        liftedArea = nil
        translation = .zero
        returnTask?.cancel()
        returningArea = returnsToPlace ? area : nil
        if returnsToPlace, area != nil {
            returnTask = Task { [weak self] in
                try? await Task.sleep(for: Self.returnDuration)
                // 戻している最中に次の区域を浮かせたら(取り消されたら)、そちらを消さないようここで止める。
                guard !Task.isCancelled else { return }
                // 戻りきった形は、下の地図のポリゴンと入れ替わるように薄く消す。
                withAnimation(.easeOut(duration: 0.15)) {
                    self?.returningArea = nil
                }
            }
        }
        return area
    }
}

/// 長押しで浮かせた区域を、地図の上に重ねて描く。地図と同じ大きさで重ねること(形は地図のビューの座標で持っている)。
///
/// 区域の形を少し大きくして影を落とし、隠れていない地図の範囲の中央へ運んで(`LiftedAreaPlacement`)、
/// 名前の吹き出しと一緒に指の上下に付いていかせる。指を離すと元の場所へ戻る。
/// 地図のポリゴン(`MapPolygon`)には影も拡大も付けられないため、SwiftUIの図形として地図の上に描く。
struct MapLiftedAreaOverlay: View {
    let controller: MapAreaLiftController

    var body: some View {
        // 浮かせている区域と戻している区域は、同じ1つのビューで描く(分けると、離した瞬間に別のビューに替わって戻る動きが出ない)。
        if let area = controller.liftedArea ?? controller.returningArea {
            LiftedAreaPiece(liftedArea: area, translation: controller.translation, isLifted: controller.liftedArea != nil)
                // 区域が変わったら(続けて別の場所を長押ししたら)、浮かせる動きを最初からやり直す。
                .id(area.area.code)
                .transition(.opacity)
        }
    }
}

private struct LiftedAreaPiece: View {
    let liftedArea: LiftedArea
    let translation: CGSize
    /// falseになったら(指を離したら)、元の場所へ戻す。
    let isLifted: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 出した直後はfalseにしておき、onAppearでtrueにして「持ち上がって中央へ運ばれる」動きを見せる。
    @State private var isRaised = false

    /// 浮かせたときの拡大率。1.04では浮いたと気づきにくかったため、ひと回り大きくした(2026-12)。
    private static let raisedScale: CGFloat = 1.08

    private var placement: LiftedAreaPlacement {
        guard isRaised else { return .identity }
        // 動きを減らす設定でも、指に隠れないよう中央へは運ぶ(拡大だけやめる)。
        return LiftedAreaPlacement.centered(
            outlineBounds: liftedArea.outline.boundingRect,
            in: liftedArea.visibleArea,
            raisedScale: reduceMotion ? 1 : Self.raisedScale
        )
    }

    /// 吹き出しの下端の点を置く位置。運んだ形の中心(隠れていない地図の範囲の中央)。
    private var calloutLocation: CGPoint {
        let bounds = liftedArea.outline.boundingRect
        return placement.apply(to: CGPoint(x: bounds.midX, y: bounds.midY))
    }

    private var isReadyToOpen: Bool {
        MapAreaLiftSwipe.opensDetail(after: translation)
    }

    var body: some View {
        let placement = placement
        let calloutLocation = calloutLocation
        OutlineShape(path: liftedArea.outline)
            // 飛び地(穴)は塗らない。
            .fill(Color.teal.opacity(isRaised ? 0.45 : 0.2), style: FillStyle(eoFill: true))
            .overlay {
                OutlineShape(path: liftedArea.outline)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            }
            .shadow(color: .black.opacity(isRaised ? 0.3 : 0), radius: 12, y: 8)
            // 形は地図全体の座標で持っているので、左上を基準に拡大してから中央へずらす(`LiftedAreaPlacement`)。
            .scaleEffect(placement.scale, anchor: .topLeading)
            .offset(placement.offset)
            // 吹き出しは下端の点が運んだ形の中心に来るように置く。図形の大きさを変えないようoverlayで重ねる。
            .overlay(alignment: .topLeading) {
                MapAreaNameCallout(
                    name: liftedArea.area.name,
                    isVisited: liftedArea.isVisited,
                    swipeHint: isLifted ? (isReadyToOpen ? .release : .swipeUp) : nil
                )
                .fixedSize()
                .alignmentGuide(.leading) { $0.width / 2 }
                .alignmentGuide(.top) { $0.height }
                .offset(x: calloutLocation.x, y: calloutLocation.y)
                // 戻っている間は名前を消していく(指を離した後の吹き出しは`MapScreen`が地図の上に出す)。
                .opacity(isLifted ? 1 : 0)
            }
            .offset(y: reduceMotion ? 0 : MapAreaLiftSwipe.liftOffset(for: translation))
            .animation(.snappy(duration: 0.2), value: isReadyToOpen)
            // 指を離せば開く所まで来たことを、指でも分かるようにする。
            .sensoryFeedback(.selection, trigger: isReadyToOpen) { _, isReady in isReady }
            // 眺めるだけのもの。指を離した後の地図の操作を妨げない。
            .allowsHitTesting(false)
            .onAppear {
                withAnimation(raiseAnimation) {
                    isRaised = isLifted
                }
            }
            .onChange(of: isLifted) { _, isLifted in
                withAnimation(isLifted ? raiseAnimation : returnAnimation) {
                    isRaised = isLifted
                }
            }
    }

    /// 浮かせて中央へ運ぶ動き。動きを減らす設定では、動かさずにその場で切り替える。
    private var raiseAnimation: Animation? {
        reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.2)
    }

    /// 元の場所へ戻す動き。`MapAreaLiftController.returnDuration`のうちに戻りきる長さにする。
    private var returnAnimation: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.22)
    }
}

/// 地図のビューの座標で作った`Path`をそのまま描く図形。
private struct OutlineShape: Shape {
    let path: Path

    func path(in rect: CGRect) -> Path {
        path
    }
}

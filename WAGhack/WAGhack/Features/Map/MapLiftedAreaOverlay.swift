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
    /// 市(23区)まるごとから区へ切り替えている最中の、元の市の形(1.8.0 (30))。切り替えの演出の間だけある。
    private(set) var narrowing: LiftedAreaNarrowing?
    private var returnTask: Task<Void, Never>?
    private var narrowingTask: Task<Void, Never>?

    func lift(_ area: LiftedArea) {
        returnTask?.cancel()
        narrowingTask?.cancel()
        narrowing = nil
        returningArea = nil
        translation = .zero
        liftedArea = area
    }

    /// 浮かせている市(23区)まるごとを、その中の区`ward`に切り替える。市の形が区へ向かって大きくなりながら
    /// 区の境が浮かび、区だけが残る(`MapLiftedAreaOverlay`)。市を浮かせていなければ、区をそのまま浮かせる。
    /// 都道府県から市(23区)・市区町村へ一段降りるときも同じ演出を使う(1.8.0 (31)。`ward`が下の段、`wardLines`が県の中の境)。
    /// - Parameter wardLines: 市の中の区の境(地図のビューの座標)。
    func narrow(to ward: LiftedArea, wardLines: Path) {
        guard let city = liftedArea else {
            lift(ward)
            return
        }
        lift(ward)
        narrowing = LiftedAreaNarrowing(city: city, wardLines: wardLines)
        narrowingTask = Task { [weak self] in
            try? await Task.sleep(for: LiftedAreaNarrowing.zoomDuration)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: LiftedAreaNarrowing.fadeOutSeconds)) {
                self?.narrowing = nil
            }
        }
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
        // 切り替えの途中で離したら、市の形はすぐ消し、区をいつもどおり元の場所へ戻す。
        narrowingTask?.cancel()
        narrowing = nil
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
/// 区域の形を地図と同じ色(`LiftedAreaLook`)で少し大きくして影を落とし、隠れていない地図の範囲の上半分へ運んで(`LiftedAreaPlacement`)、
/// 名前の吹き出しと一緒に指の上下に付いていかせる。指を離すと元の場所へ戻る。
/// 地図のポリゴン(`MapPolygon`)には影も拡大も付けられないため、SwiftUIの図形として地図の上に描く。
struct MapLiftedAreaOverlay: View {
    let controller: MapAreaLiftController

    var body: some View {
        ZStack {
            content
        }
    }

    @ViewBuilder
    private var content: some View {
        // 区へ切り替えている間は、元の市の形を区の下に描く。
        if let narrowing = controller.narrowing, let ward = controller.liftedArea {
            LiftedAreaNarrowingPiece(narrowing: narrowing, ward: ward)
                .id("narrowing/\(narrowing.city.area.code)/\(ward.area.code)")
                .transition(.opacity)
        }
        // 浮かせている区域と戻している区域は、同じ1つのビューで描く(分けると、離した瞬間に別のビューに替わって戻る動きが出ない)。
        if let area = controller.liftedArea ?? controller.returningArea {
            LiftedAreaPiece(
                liftedArea: area, translation: controller.translation, isLifted: controller.liftedArea != nil,
                isNarrowedFromCity: controller.narrowing != nil
            )
                // 区域が変わったら(続けて別の場所を長押ししたら)、浮かせる動きを最初からやり直す。
                .id(area.area.code)
                .transition(.opacity)
        }
    }
}

/// 市(23区)まるごとから区へ切り替える演出(1.8.0 (30)、ユーザーの指定)。
///
/// 1. 浮かせていた市の形を、中の区が浮かせる位置の中央で一回り大きく(`diveZoom`倍)なるまで大きくしながら、
///    区の境を浮かび上がらせる(市の中へ潜っていく見た目。`zoomSeconds`)。
/// 2. 区の形がその大きさで現れ、市の形は消える。区はいつもの浮かせた大きさへ落ち着く(`settleSeconds`)。
/// 市と区の形は同じ地図のビューの座標で持っているので、市の形に区の置き方をそのまま当てれば、区の所が区の位置に重なる。
struct LiftedAreaNarrowing {
    /// 市の形が大きくなるまでの時間。区の形はこの後半で現れる。
    static let zoomDuration: Duration = .milliseconds(250)
    static let zoomSeconds = 0.25
    /// 大きくなった市の形が消えるまでの時間。
    static let fadeOutSeconds = 0.15
    /// 現れた区が、いつもの浮かせた大きさへ落ち着くまでの時間。
    static let settleSeconds = 0.25
    /// 潜り込むときの、区のいつもの浮かせた大きさに対する倍率(見える範囲に収まる大きさまで)。
    static let diveZoom: CGFloat = 2

    /// 区を潜り込んだ大きさで置く置き方。市の形はここまで大きくし、区の形はここから落ち着かせる。
    static func divePlacement(of ward: LiftedArea) -> LiftedAreaPlacement {
        LiftedAreaPlacement.centered(
            outlineBounds: ward.outline.boundingRect, in: ward.visibleArea, side: LiftedAreaPlacement.displaySide * diveZoom
        )
    }

    /// 切り替える前に浮かせていた市(23区)まるごと。
    let city: LiftedArea
    /// 市の中の区の境(地図のビューの座標)。
    let wardLines: Path
}

private struct LiftedAreaNarrowingPiece: View {
    let narrowing: LiftedAreaNarrowing
    let ward: LiftedArea

    /// 出した直後はfalseにしておき、onAppearでtrueにして、市の置き方から区へ潜り込んだ置き方へ大きくする。
    @State private var isZoomed = false

    var body: some View {
        let cityPlacement = LiftedAreaPlacement.centered(
            outlineBounds: narrowing.city.outline.boundingRect, in: narrowing.city.visibleArea
        )
        let placement = isZoomed ? LiftedAreaNarrowing.divePlacement(of: ward) : cityPlacement
        // `scaleEffect`で大きくすると線まで太くなるので、形の方を動かす(`PlacedOutlineShape`)。
        // 市の外周の太さは、切り替える前の市の形(`LiftedAreaPiece`)と同じにする。
        let outlineWidth = LiftedAreaPiece.outlineWidth
        // 上の段は地図での色のまま描く(`LiftedAreaLook`)。下の段がその上に現れ、上の段が消えていくので、色も上の段から下の段へ移る。
        let look = LiftedAreaLook(narrowing.city.tone)
        ZStack {
            // 影は下地の形だけから落とす(`LiftedAreaPiece`と同じ理由)。
            PlacedOutlineShape(path: narrowing.city.outline, placement: placement)
                .fill(LiftedAreaLook.backing, style: FillStyle(eoFill: true))
                .shadow(color: .black.opacity(0.3), radius: 12, y: 8)
            PlacedOutlineShape(path: narrowing.city.outline, placement: placement)
                .fill(look.fill, style: FillStyle(eoFill: true))
            PlacedOutlineShape(path: narrowing.wardLines, placement: placement)
                .stroke(.white.opacity(isZoomed ? 0.9 : 0), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            PlacedOutlineShape(path: narrowing.city.outline, placement: placement)
                .stroke(look.stroke, style: StrokeStyle(lineWidth: outlineWidth, lineCap: .round, lineJoin: .round))
        }
        .allowsHitTesting(false)
        .onAppear {
            withAnimation(.easeInOut(duration: LiftedAreaNarrowing.zoomSeconds)) {
                isZoomed = true
            }
        }
    }
}

/// 地図のビューの座標で作った`Path`を、置き方(`LiftedAreaPlacement`)で動かして描く図形。
/// 拡大率とずれを形の方で動かすので、線の太さは変わらない。置き方の変化はアニメーションで補間される。
nonisolated private struct PlacedOutlineShape: Shape {
    let path: Path
    var scale: CGFloat
    var offset: CGSize

    init(path: Path, placement: LiftedAreaPlacement) {
        self.path = path
        scale = placement.scale
        offset = placement.offset
    }

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(scale, AnimatablePair(offset.width, offset.height)) }
        set {
            scale = newValue.first
            offset = CGSize(width: newValue.second.first, height: newValue.second.second)
        }
    }

    func path(in rect: CGRect) -> Path {
        path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: offset.width, ty: offset.height))
    }
}

private struct LiftedAreaPiece: View {
    let liftedArea: LiftedArea
    let translation: CGSize
    /// falseになったら(指を離したら)、元の場所へ戻す。
    let isLifted: Bool
    /// 市(23区)まるごとから切り替えて浮かせた区か。元の場所から持ち上げず、市の形が潜り込んだ大きさで現れて
    /// いつもの浮かせた大きさへ落ち着く(`LiftedAreaNarrowing`)。
    let isNarrowedFromCity: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// 出した直後はfalseにしておき、onAppearでtrueにして「持ち上がって中央へ運ばれる」動きを見せる。
    @State private var isRaised = false
    /// 市から切り替えた区を、潜り込んだ大きさで薄く現れさせるための不透明度と、その大きさで置いているか。
    @State private var appearance: Double = 1
    @State private var isDiving = false

    /// 浮かせたときの拡大率。1.04では浮いたと気づきにくかったため、ひと回り大きくした(2026-12)。
    static let raisedScale: CGFloat = 1.08
    /// 浮かせた形の外周の太さ(pt)。拡大率によらず同じ太さにする(以前は線ごと1.08倍していたので、その見た目に合わせる)。
    static let outlineWidth: CGFloat = 3.2
    /// 吹き出しの下端の点と、形の上端との間(pt)。
    static let calloutGap: CGFloat = 4

    private var placement: LiftedAreaPlacement {
        if isDiving {
            return LiftedAreaNarrowing.divePlacement(of: liftedArea)
        }
        guard isRaised else { return .identity }
        // 動きを減らす設定でも、指に隠れないよう中央へ運び、いつもの大きさで見せる。
        return LiftedAreaPlacement.centered(
            outlineBounds: liftedArea.outline.boundingRect,
            in: liftedArea.visibleArea,
            fallbackScale: reduceMotion ? 1 : Self.raisedScale
        )
    }

    /// 吹き出しの下端の点を置く位置。運んだ形のすぐ上の真ん中(1.8.0 (32))。
    /// 以前は形の中心に置いていたが、形を見えにくくしていたため、形の上に空けておいた所(`LiftedAreaPlacement.calloutSpace`)へ出す。
    /// 形も吹き出しも見える範囲の上半分に収まり、押している指から離れる。
    private var calloutLocation: CGPoint {
        let bounds = liftedArea.outline.boundingRect
        let top = placement.apply(to: CGPoint(x: bounds.midX, y: bounds.minY))
        return CGPoint(x: top.x, y: top.y - Self.calloutGap)
    }

    private var isReadyToOpen: Bool {
        MapAreaLiftSwipe.opensDetail(after: translation)
    }

    var body: some View {
        let placement = placement
        let calloutLocation = calloutLocation
        // 形は地図全体の座標で持っているので、左上を基準に拡大してから中央へずらす(`LiftedAreaPlacement`)。
        // `scaleEffect`で大きくすると線まで太くなる(上の段から降りてきた小さな区は十数倍にするので、線が太い帯になった)ため、
        // 形の方を動かす(`PlacedOutlineShape`、1.8.0 (31))。
        let look = LiftedAreaLook(liftedArea.tone)
        // 地図での色のまま浮かせる(1.8.0 (32)、ユーザーの指定)。運んだ先の地図が透けて紛らわしくならないよう、
        // 下に白っぽい下地を敷く(浮かせている間だけ。元の場所では地図の同じ色の上に重なるので敷かない)。
        PlacedOutlineShape(path: liftedArea.outline, placement: placement)
            // 飛び地(穴)は塗らない。
            .fill(LiftedAreaLook.backing.opacity(isRaised ? 1 : 0), style: FillStyle(eoFill: true))
            // 影は下地の形だけから落とす。塗り・縁取りを重ねた全体に付けると、浮かせる・戻す・潜り込む動きの1コマごとに、
            // 地図の大きさの画像を画面外で描いてからぼかすことになり重い(区域の形はほぼ下地と同じなので見た目は変わらない)。
            .shadow(color: .black.opacity(isRaised ? 0.3 : 0), radius: 12, y: 8)
            .overlay {
                PlacedOutlineShape(path: liftedArea.outline, placement: placement)
                    .fill(look.fill, style: FillStyle(eoFill: true))
            }
            .overlay {
                PlacedOutlineShape(path: liftedArea.outline, placement: placement)
                    .stroke(look.stroke, style: StrokeStyle(lineWidth: Self.outlineWidth, lineCap: .round, lineJoin: .round))
            }
            // 吹き出しは下端の点が運んだ形の上端に来るように置く。図形の大きさを変えないようoverlayで重ねる。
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
            .opacity(appearance)
            .animation(.snappy(duration: 0.2), value: isReadyToOpen)
            // 指を離せば開く所まで来たことを、指でも分かるようにする。
            .sensoryFeedback(.selection, trigger: isReadyToOpen) { _, isReady in isReady }
            // 眺めるだけのもの。指を離した後の地図の操作を妨げない。
            .allowsHitTesting(false)
            .onAppear {
                if isNarrowedFromCity, isLifted, !reduceMotion {
                    // 市の形が潜り込んだ大きさまで大きくなる終わりごろに、同じ大きさで現れ、いつもの大きさへ落ち着く。
                    let zoom = LiftedAreaNarrowing.zoomSeconds
                    isRaised = true
                    isDiving = true
                    appearance = 0
                    withAnimation(.easeIn(duration: zoom * 0.4).delay(zoom * 0.6)) {
                        appearance = 1
                    }
                    withAnimation(.spring(duration: LiftedAreaNarrowing.settleSeconds, bounce: 0.15).delay(zoom)) {
                        isDiving = false
                    }
                    return
                }
                withAnimation(raiseAnimation) {
                    isRaised = isLifted
                }
            }
            .onChange(of: isLifted) { _, isLifted in
                withAnimation(isLifted ? raiseAnimation : returnAnimation) {
                    isDiving = false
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

/// 浮かせた形の色。地図での塗り分け(`MunicipalityPuzzleLayer`)と同じ色にする(1.8.0 (32)、ユーザーの指定)。
///
/// 地図では塗らない区域(未訪問の市区町村・都道府県)も、浮かせると下地(`backing`)の上に描くので形が見える。
/// 外周の線は地図より太く描く(`LiftedAreaPiece.outlineWidth`)ので、未訪問の薄い灰色は地図の線より少し濃くして読めるようにする。
struct LiftedAreaLook {
    let fill: Color
    let stroke: Color

    /// 浮かせた形の下に敷く下地。運んだ先の地図が透けて、浮かせた区域の色と混ざらないようにする。
    static let backing = Color(uiColor: .systemBackground).opacity(0.7)
    /// 未訪問の区域の外周。地図の線(`MunicipalityPieceStyle.unvisitedStroke`)と同じ灰色を、太い線でも沈まない濃さにする。
    private static let unvisitedStroke = MapOverlayColor.adaptiveOpacity(.systemGray, light: 0.7, dark: 0.8)

    init(_ tone: LiftedAreaTone) {
        switch tone {
        case .municipality(isVisited: true, _):
            // 訪れた区域は地図のピース(`MunicipalityPieceStyle`)と同じtealにする。
            fill = .teal.opacity(0.35)
            stroke = .teal.opacity(0.9)
        case .municipality(isVisited: false, let tint):
            switch tint {
            case .none: fill = .clear
            case .tokyoSpecialWards: fill = TokyoSpecialWardsStyle.fill
            case .designatedCity: fill = DesignatedCityStyle.fill
            }
            stroke = Self.unvisitedStroke
        case .city(let isTokyoSpecialWards, let isCompleted):
            // 市まるごとは、地図で外周を描いていない(区を1つも訪れていない)市でも青・紫で描き、市であることが分かるようにする。
            fill = isTokyoSpecialWards ? TokyoSpecialWardsStyle.fill : DesignatedCityStyle.fill
            if isCompleted {
                stroke = CompletedAreaStyle.frameStroke(subdued: false)
            } else {
                stroke = isTokyoSpecialWards
                    ? TokyoSpecialWardsStyle.outlineStroke(subdued: false)
                    : DesignatedCityStyle.outlineStroke(subdued: false)
            }
        case .prefecture(let level):
            fill = PrefectureConquestStyle.fill(for: level)
            switch level {
            case .complete: stroke = CompletedAreaStyle.prefectureBorder
            case .unvisited: stroke = PrefectureBorderStyle.stroke
            default: stroke = PrefectureConquestStyle.outlineStroke
            }
        }
    }
}

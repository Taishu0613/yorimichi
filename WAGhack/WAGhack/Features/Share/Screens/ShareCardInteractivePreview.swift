import AVFoundation
import SwiftUI

/// シェア画面のプレビュー(1.8.0 (11))。写真を敷いたカードは、プレビューの上で箱(ポリゴン「大きく」ならポリゴンと箱のまとまり)を動かせる。
///
/// - タップ: タップした所に一番近い7つの位置(`ShareCardPlacement`)に寄せる。
/// - ドラッグ: モードの切り替えなしで、そのまま指で動かす。1.8.0 (17)から、ポリゴンとテキスト(箱)の触った方だけが動く
///   (どちらにも触れていなければテキスト)。離したとき7つの位置の近くなら吸い付く(`ShareCardPosition.snapDelta`)。
///   インスタのストーリーズのように、真ん中の線に合うと細いガイド線を出す。
/// - 動かしたら、プレビューの右上に小さな↺を出し、押すとレイアウトの初めの位置に戻す(1.8.0 (17))。
/// - ピンチ: ポリゴン「大きく」のとき、ポリゴンの大きさを変える(0.6〜1.4倍)。
/// (10)の「位置を調整」(別の画面)と(9)の「タップで上・真ん中・下」を、ボタンを増やさずにここへまとめた。
///
/// 写真を敷いたカードは、書き出すのと同じView(`ShareCardCanvas`)を、書き出すときと同じ外観(ライト・標準の文字サイズ)で
/// カードの大きさ(pt)に組み、画面の幅に縮めて描く(指の動きに合わせて描き直すため。画像にすると1コマごとに書き出すことになり重い)。
/// 写真が無いカードは動かせないので、共有する画像をそのまま縮めて見せる(`ShareCardPreview`)。
///
/// 動画(1.8.0 (14))は、動画を音を消してくり返し流し(`ShareVideoPlayback`)、その上に透明なステッカーのカードを重ねる。
/// ステッカーは書き出しと同じく、動画の画面に縦横比を保って真ん中に収める(`ShareVideoExporter.stickerFrame`)。
/// ピンチはまとまり全体の大きさ(`ShareCardPosition.contentScale`)を変える。
/// 左上の小さなボタンで再生・一時停止を切り替える(1.8.0 (19))。
///
/// 指を動かしている間の位置はこの画面だけで持ち(`livePosition`)、離したときに`position`へ入れる(1.8.1 (3))。
/// 1コマごとに`position`を書き換えると、シェア画面全体(選択肢・ほかのページ)が1コマごとに組み直され、iPhone 13などで重かったため。
///
/// 写真・動画を2つ以上敷いたとき(1.8.0 (25))は、めくるプレビュー(`ShareCardPagedPreview`)の1ページとして使う。
/// そのときは形にも文字にも触れていない所のドラッグでは何も動かさず、横にはじいたらめくる(`onPageSwipe`)。
struct ShareCardInteractivePreview: View {
    /// 最後に組んだカード。位置だけはこの画面の`position`に差し替えて描く。
    let model: ShareCardModel?
    let rendered: RenderedShareCard?
    let size: ShareCardSize
    @Binding var position: ShareCardPosition
    /// 指を動かしている間はtrue。シェア画面はこの間スクロールを止め、共有する画像の書き出しを離すまで待つ。
    @Binding var isInteracting: Bool
    /// ↺で戻す位置(レイアウトごとの初めの位置)。今の位置がこれと違うときだけ↺を出す。
    var initialPosition: ShareCardPosition = .initial
    /// 動画のステッカーのとき、下に流す動画と、その大きさ(縦横比を決める)。
    /// めくるプレビューで見ていないページは`player`をnilにし、動画の1コマ目(`poster`)を出す(流すのは見ているページだけ、1.8.0 (25))。
    var video: (player: AVPlayer?, poster: UIImage?, displaySize: CGSize)? = nil
    /// 動画を一時停止にしているか(プレビューの左上のボタンで切り替える、1.8.0 (19))。動画が無ければ使わない。
    var isVideoPaused: Binding<Bool>? = nil
    /// 形にも文字にも触れていない所を横にはじいたときに呼ぶ(めくるプレビュー、1.8.0 (25))。左へはじけば1、右へは-1。
    /// nilのとき((24)までと1つだけのとき)は、そこからのドラッグでも文字を動かす。
    /// カードの上ではこのドラッグがプレビューのスクロールより先に指を取るので、めくるのはここで受けて知らせる
    /// (カードの外の余白からは、ふつうにスクロールしてめくれる)。
    var onPageSwipe: ((Int) -> Void)? = nil

    private var allowsPageSwipe: Bool { onPageSwipe != nil }

    /// これより長く横にはじいたら、めくる(画面のpt。指を離した後の勢いも含める)。
    private static let pageSwipeDistance: CGFloat = 60
    /// プレビューの下の操作の案内を出すか。めくるプレビューでは、ページの外に1つだけ出す。
    var showsHint = true

    /// 箱とポリゴンの枠(カードのpt、ずらした後)。触った方を決めるのと、離したときの吸い付きに使う。
    /// 描くものには使わないので、変わっても描き直さないよう観測しない入れ物に置く(動かす1コマごとに変わるため)。
    @State private var frames = MeasuredFrames()
    /// 指を動かしている間の位置。離したら`position`に入れてnilに戻す。
    @State private var livePosition: ShareCardPosition?
    @State private var dragStart: DragStart?
    @State private var magnifyStart: CGFloat?
    @State private var guides = ShareCardGuides()

    @MainActor
    private final class MeasuredFrames {
        var text: CGRect?
        var polygon: CGRect?
    }

    /// 今描く位置。指を動かしている間はこの画面で持つ位置。
    private var displayedPosition: ShareCardPosition { livePosition ?? position }

    /// これより短い指の動きはタップとみなす(画面のpt)。
    private static let tapSlop: CGFloat = 6

    /// 指で動かすもの。
    private enum DragTarget {
        case text
        case polygon
        /// 形にも文字にも触れていない(`onPageSwipe`があるとき)。何も動かさず、離したときに動いていなければタップとして寄せる。
        case none
    }

    private struct DragStart {
        let target: DragTarget
        /// 指を置いたときのずれ(`offset`か`polygonOffset`)。
        let offset: CGSize
        /// 指を置いたときの、動かすものの枠(カードのpt)。
        let frame: CGRect
        var hasMoved = false
    }

    var body: some View {
        if let model, model.usesPhotoLayout, model.size == size {
            VStack(spacing: 8) {
                livePreview(model)
                if showsHint {
                    Self.hint(isVideoSticker: model.isVideoSticker)
                }
            }
        } else {
            ShareCardPreview(rendered: rendered, size: size)
        }
    }

    /// プレビューの下の操作の案内。
    static func hint(isVideoSticker: Bool) -> some View {
        Label(
            isVideoSticker ? "タップで寄せる・形と文字はドラッグで別々に・ピンチで大きさ" : "タップで寄せる・形と文字はドラッグで別々に動かす",
            systemImage: "hand.tap"
        )
        .font(.footnote.weight(.semibold))
        .foregroundStyle(Pop.muted)
    }

    private func livePreview(_ model: ShareCardModel) -> some View {
        var live = model
        live.position = displayedPosition
        let cardSize = model.size.pointSize
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let video = model.isVideoSticker ? video : nil
        let aspectRatio = video.map { $0.displaySize.width / max($0.displaySize.height, 1) } ?? cardSize.width / cardSize.height
        return GeometryReader { proxy in
            let scale = min(proxy.size.width / cardSize.width, proxy.size.height / cardSize.height)
            ZStack {
                if let video {
                    if let player = video.player {
                        ShareVideoPlayerView(player: player)
                            .frame(width: proxy.size.width, height: proxy.size.height)
                            .background(Color.black)
                    } else {
                        Color.black
                            .overlay {
                                if let poster = video.poster {
                                    Image(uiImage: poster)
                                        .resizable()
                                        .scaledToFit()
                                }
                            }
                            .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                }
                ShareCardCanvas(model: live)
                    .frame(width: cardSize.width, height: cardSize.height)
                    .environment(\.colorScheme, .light)
                    .dynamicTypeSize(.large)
                    .onPreferenceChange(ShareCardTextFrameKey.self) { frame in
                        Task { @MainActor in frames.text = frame }
                    }
                    .onPreferenceChange(ShareCardPolygonFrameKey.self) { frame in
                        Task { @MainActor in frames.polygon = frame }
                    }
                    .overlay { guideLines(cardSize: cardSize) }
                    .scaleEffect(scale, anchor: .topLeading)
                    .frame(width: cardSize.width * scale, height: cardSize.height * scale, alignment: .topLeading)
                    .contentShape(Rectangle())
                    .gesture(dragGesture(scale: scale, cardSize: cardSize).simultaneously(with: magnifyGesture(model: model)))
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
            .clipShape(shape)
            .overlay(shape.stroke(Pop.border, lineWidth: 1))
            // 影はカードと同じ角丸の形から落とす。中身(カード・動画)に影を付けると、指で動かすたび・動画の1コマごとに
            // カード全体を画面外で描き直して影の形を求め直すため重い。形だけなら一度描けば使い回せる。
            // 中身は角丸いっぱいに描かれる(縦横比をそろえてある・動画は黒で埋める)ので、下の白は見えない。
            .background(shape.fill(Color.white).shadow(color: .black.opacity(0.12), radius: 10, y: 4))
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityLabel(model.isVideoSticker ? "シェアする動画のプレビュー" : "シェアする画像のプレビュー")
            .accessibilityHint("タップした所に箱を寄せます")
            // まとめた読み上げ(`accessibilityElement`)の外に置き、↺・再生/一時停止はボタンとして読み上げる。
            .overlay(alignment: .topTrailing) { resetButton }
            .overlay(alignment: .topLeading) {
                if video?.player != nil, let isVideoPaused {
                    playPauseButton(isPaused: isVideoPaused)
                }
            }
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .frame(maxHeight: 440)
        .frame(maxWidth: .infinity)
    }

    /// 動かした位置を初めの位置に戻す小さなボタン(書き出す画像には入らない)。動かしていないときは出さない。
    @ViewBuilder
    private var resetButton: some View {
        if position != initialPosition, !isInteracting {
            Button {
                withAnimation(.snappy) { position = initialPosition }
            } label: {
                Image(systemName: "arrow.counterclockwise")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Pop.ink)
                    .frame(width: 30, height: 30)
                    .background(.regularMaterial, in: Circle())
                    .overlay(Circle().stroke(Pop.border, lineWidth: 1))
            }
            .buttonStyle(.plain)
            .padding(8)
            .accessibilityLabel("位置を元に戻す")
            .transition(.opacity)
        }
    }

    /// 動画の再生・一時停止を切り替える小さなボタン(1.8.0 (19)、書き出す動画には入らない)。↺と反対の左上に、同じ見た目で置く。
    /// プレビューのタップは箱を寄せる操作なので、再生・一時停止はこのボタンだけで切り替える。
    private func playPauseButton(isPaused: Binding<Bool>) -> some View {
        Button {
            isPaused.wrappedValue.toggle()
        } label: {
            Image(systemName: isPaused.wrappedValue ? "play.fill" : "pause.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(Pop.ink)
                .frame(width: 30, height: 30)
                .background(.regularMaterial, in: Circle())
                .overlay(Circle().stroke(Pop.border, lineWidth: 1))
                .contentTransition(.symbolEffect(.replace))
        }
        .buttonStyle(.plain)
        .padding(8)
        .accessibilityLabel(isPaused.wrappedValue ? "動画を再生" : "動画を一時停止")
    }

    /// 真ん中の線に合ったときの細いガイド線(書き出す画像には入らない)。
    private func guideLines(cardSize: CGSize) -> some View {
        ZStack {
            if guides.vertical {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: 1, height: cardSize.height)
                    .shadow(color: .black.opacity(0.4), radius: 1)
            }
            if guides.horizontal {
                Rectangle()
                    .fill(Color.white)
                    .frame(width: cardSize.width, height: 1)
                    .shadow(color: .black.opacity(0.4), radius: 1)
            }
        }
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.15), value: guides)
    }

    // MARK: - 指の動き

    /// タップとドラッグを1つで受ける(minimumDistance 0)。指を置いた時点でスクロールを止めるため。
    ///
    /// ずれ(`offset`・`polygonOffset`)は動画のステッカーの大きさ(`contentScale`)の中で掛かるので、
    /// 画面での動き(カードのpt)を`contentScale`で割ってからずれに足す。
    private func dragGesture(scale: CGFloat, cardSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                var start = dragStart ?? makeDragStart(at: CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale))
                // 何にも触れていなければ、めくる指(ページのスクロール)を止めない。
                if start.target != .none, !isInteracting {
                    isInteracting = true
                }
                if !start.hasMoved, hypot(value.translation.width, value.translation.height) < Self.tapSlop {
                    dragStart = start
                    return
                }
                start.hasMoved = true
                dragStart = start
                guard start.target != .none else { return }
                let moved = CGSize(width: value.translation.width / scale, height: value.translation.height / scale)
                let aligned = ShareCardPosition.alignedToCenterLines(offset: moved, groupFrameWithoutOffset: start.frame, cardSize: cardSize)
                setOffset(for: start, visualDelta: aligned.offset)
                guides = aligned.guides
            }
            .onEnded { value in
                defer {
                    dragStart = nil
                    guides = ShareCardGuides()
                    isInteracting = magnifyStart != nil
                }
                guard let start = dragStart, start.hasMoved else {
                    // タップ: タップした所に一番近い位置へまとまりを寄せる。
                    let point = CGPoint(x: value.location.x / scale / cardSize.width, y: value.location.y / scale / cardSize.height)
                    withAnimation(.snappy) {
                        livePosition = displayedPosition.placed(at: .nearest(toUnitPoint: point))
                        commitIfFinished(stillMagnifying: magnifyStart != nil)
                    }
                    return
                }
                guard start.target != .none else {
                    // 何にも触れずに横へはじいたら、隣の写真・動画へめくる。
                    let predicted = value.predictedEndTranslation
                    if abs(predicted.width) > Self.pageSwipeDistance, abs(predicted.width) > abs(predicted.height) {
                        onPageSwipe?(predicted.width < 0 ? 1 : -1)
                    }
                    return
                }
                let current = displayedPosition
                let moved = CGSize(
                    width: (currentOffset(of: start.target).width - start.offset.width) * current.contentScale,
                    height: (currentOffset(of: start.target).height - start.offset.height) * current.contentScale
                )
                let frame = start.frame.offsetBy(dx: moved.width, dy: moved.height)
                let snap = ShareCardPosition.snapDelta(for: frame, in: ShareCardInsets.photoContentArea(size), cardSize: cardSize)
                withAnimation(.snappy) {
                    setOffset(for: start, visualDelta: CGSize(width: moved.width + snap.width, height: moved.height + snap.height))
                    commitIfFinished(stillMagnifying: magnifyStart != nil)
                }
            }
    }

    /// 指を置いた所で、動かすものを決める。箱を先に見る(重ねる並びでは箱がポリゴンの上にあるため)。
    private func makeDragStart(at point: CGPoint) -> DragStart {
        let current = displayedPosition
        if let textFrame = frames.text, textFrame.contains(point) {
            return DragStart(target: .text, offset: current.offset, frame: textFrame)
        }
        if let polygonFrame = frames.polygon, polygonFrame.contains(point) {
            return DragStart(target: .polygon, offset: current.polygonOffset, frame: polygonFrame)
        }
        if allowsPageSwipe {
            return DragStart(target: .none, offset: .zero, frame: .zero)
        }
        return DragStart(target: .text, offset: current.offset, frame: frames.text ?? .zero)
    }

    private func currentOffset(of target: DragTarget) -> CGSize {
        switch target {
        case .text, .none: displayedPosition.offset
        case .polygon: displayedPosition.polygonOffset
        }
    }

    /// 指を置いたときのずれに、画面での動き(カードのpt)を足す。指を離すまでは`livePosition`だけを変える。
    private func setOffset(for start: DragStart, visualDelta: CGSize) {
        var current = displayedPosition
        let contentScale = max(current.contentScale, 0.01)
        let offset = CGSize(
            width: start.offset.width + visualDelta.width / contentScale,
            height: start.offset.height + visualDelta.height / contentScale
        )
        switch start.target {
        case .text: current.offset = offset
        case .polygon: current.polygonOffset = offset
        case .none: return
        }
        livePosition = current
    }

    /// 指をすべて離したら、動かした位置をシェア画面(`position`)に入れる。ドラッグとピンチの片方がまだ続いていれば待つ。
    private func commitIfFinished(stillMagnifying: Bool, stillDragging: Bool = false) {
        guard !stillMagnifying, !stillDragging, let livePosition else { return }
        position = livePosition
        self.livePosition = nil
    }

    /// ピンチ。動画のステッカーはまとまり全体の大きさ、写真のカードはポリゴン「大きく」のときのポリゴンの大きさ。
    private func magnifyGesture(model: ShareCardModel) -> some Gesture {
        let isSticker = model.isVideoSticker
        let isEnabled = isSticker || model.showsLargePolygon
        return MagnifyGesture()
            .onChanged { value in
                guard isEnabled else { return }
                if !isInteracting {
                    isInteracting = true
                }
                let current = displayedPosition
                let start = magnifyStart ?? (isSticker ? current.contentScale : current.polygonScale)
                magnifyStart = start
                livePosition = isSticker
                    ? current.contentScaled(by: value.magnification, from: start)
                    : current.scaled(by: value.magnification, from: start)
            }
            .onEnded { _ in
                magnifyStart = nil
                commitIfFinished(stillMagnifying: false, stillDragging: dragStart != nil)
                isInteracting = dragStart != nil
            }
    }
}

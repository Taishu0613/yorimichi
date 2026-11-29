import AVFoundation
import SwiftUI

/// シェア画面のプレビュー(1.8.0 (11))。写真を敷いたカードは、プレビューの上で箱(ポリゴン「大きく」ならポリゴンと箱のまとまり)を動かせる。
///
/// - タップ: タップした所に一番近い7つの位置(`ShareCardPlacement`)に寄せる。
/// - ドラッグ: モードの切り替えなしで、そのまま指で動かす。離したとき7つの位置の近くなら吸い付く(`ShareCardPosition.snapped`)。
///   インスタのストーリーズのように、真ん中の線に合うと細いガイド線を出す。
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
struct ShareCardInteractivePreview: View {
    /// 最後に組んだカード。位置だけはこの画面の`position`に差し替えて描く。
    let model: ShareCardModel?
    let rendered: RenderedShareCard?
    let size: ShareCardSize
    @Binding var position: ShareCardPosition
    /// 指を動かしている間はtrue。シェア画面はこの間スクロールを止め、共有する画像の書き出しを離すまで待つ。
    @Binding var isInteracting: Bool
    /// 動画のステッカーのとき、下に流す動画と、その大きさ(縦横比を決める)。
    var video: (player: AVPlayer, displaySize: CGSize)? = nil

    /// まとまりの枠(カードのpt、ずらした後)。ドラッグを始めたときの位置と、離したときの吸い付きに使う。
    @State private var groupFrame: CGRect?
    @State private var dragStart: DragStart?
    @State private var magnifyStart: CGFloat?
    @State private var guides = ShareCardGuides()

    /// これより短い指の動きはタップとみなす(画面のpt)。
    private static let tapSlop: CGFloat = 6

    private struct DragStart {
        let offset: CGSize
        /// ずらす前の(寄せた位置の)まとまりの枠。
        let baseFrame: CGRect
        var hasMoved = false
    }

    var body: some View {
        if let model, model.usesPhotoLayout, model.size == size {
            VStack(spacing: 8) {
                livePreview(model)
                Label(model.isVideoSticker ? "タップで寄せる・ドラッグで動かす・ピンチで大きさ" : "タップで寄せる・ドラッグで動かす", systemImage: "hand.tap")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Pop.muted)
            }
        } else {
            ShareCardPreview(rendered: rendered, size: size)
        }
    }

    private func livePreview(_ model: ShareCardModel) -> some View {
        var live = model
        live.position = position
        let cardSize = model.size.pointSize
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let video = model.isVideoSticker ? video : nil
        let aspectRatio = video.map { $0.displaySize.width / max($0.displaySize.height, 1) } ?? cardSize.width / cardSize.height
        return GeometryReader { proxy in
            let scale = min(proxy.size.width / cardSize.width, proxy.size.height / cardSize.height)
            ZStack {
                if let video {
                    ShareVideoPlayerView(player: video.player)
                        .frame(width: proxy.size.width, height: proxy.size.height)
                        .background(Color.black)
                }
                ShareCardCanvas(model: live)
                    .frame(width: cardSize.width, height: cardSize.height)
                    .environment(\.colorScheme, .light)
                    .dynamicTypeSize(.large)
                    .onPreferenceChange(ShareCardGroupFrameKey.self) { frame in
                        Task { @MainActor in groupFrame = frame }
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
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .frame(maxWidth: .infinity)
            .accessibilityElement()
            .accessibilityLabel(model.isVideoSticker ? "シェアする動画のプレビュー" : "シェアする画像のプレビュー")
            .accessibilityHint("タップした所に箱を寄せます")
        }
        .aspectRatio(aspectRatio, contentMode: .fit)
        .frame(maxHeight: 440)
        .frame(maxWidth: .infinity)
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
    private func dragGesture(scale: CGFloat, cardSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                isInteracting = true
                var start = dragStart ?? DragStart(
                    offset: position.offset,
                    baseFrame: (groupFrame ?? .zero).offsetBy(dx: -position.offset.width, dy: -position.offset.height)
                )
                if !start.hasMoved, hypot(value.translation.width, value.translation.height) < Self.tapSlop {
                    dragStart = start
                    return
                }
                start.hasMoved = true
                dragStart = start
                let raw = CGSize(
                    width: start.offset.width + value.translation.width / scale,
                    height: start.offset.height + value.translation.height / scale
                )
                let aligned = ShareCardPosition.alignedToCenterLines(offset: raw, groupFrameWithoutOffset: start.baseFrame, cardSize: cardSize)
                position.offset = aligned.offset
                guides = aligned.guides
            }
            .onEnded { value in
                defer {
                    dragStart = nil
                    guides = ShareCardGuides()
                    isInteracting = magnifyStart != nil
                }
                guard let start = dragStart, start.hasMoved else {
                    // タップ: タップした所に一番近い位置へ寄せる。
                    let point = CGPoint(x: value.location.x / scale / cardSize.width, y: value.location.y / scale / cardSize.height)
                    withAnimation(.snappy) { position = position.placed(at: .nearest(toUnitPoint: point)) }
                    return
                }
                let frame = start.baseFrame.offsetBy(dx: position.offset.width, dy: position.offset.height)
                withAnimation(.snappy) {
                    position = position.snapped(groupFrame: frame, in: ShareCardInsets.photoContentArea(size), cardSize: cardSize)
                }
            }
    }

    /// ピンチ。動画のステッカーはまとまり全体の大きさ、写真のカードはポリゴン「大きく」のときのポリゴンの大きさ。
    private func magnifyGesture(model: ShareCardModel) -> some Gesture {
        let isSticker = model.isVideoSticker
        let isEnabled = isSticker || model.showsLargePolygon
        return MagnifyGesture()
            .onChanged { value in
                guard isEnabled else { return }
                isInteracting = true
                let start = magnifyStart ?? (isSticker ? position.contentScale : position.polygonScale)
                magnifyStart = start
                position = isSticker
                    ? position.contentScaled(by: value.magnification, from: start)
                    : position.scaled(by: value.magnification, from: start)
            }
            .onEnded { _ in
                magnifyStart = nil
                isInteracting = dragStart != nil
            }
    }
}

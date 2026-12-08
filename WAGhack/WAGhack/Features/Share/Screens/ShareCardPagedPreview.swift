import AVFoundation
import SwiftUI

/// 写真・動画を2つ以上敷いたときのプレビュー(1.8.0 (25))。左右にめくって切り替え、下の点で今どれかを示す。
///
/// 各ページは1つのときと同じプレビュー(`ShareCardInteractivePreview`)で、ポリゴンとテキストの位置はページごとに動かせる。
/// 形にも文字にも触れていない所を横にはじくか、カードの外の余白を横にドラッグするとめくれる(形や文字に触れたらそちらを動かし、めくらない)。
/// 動画を流すのは見ているページだけ(ほかのページは1コマ目を出す)。動画を4つ選んでもプレイヤーは1つで済む。
struct ShareCardPagedPreview: View {
    struct Page: Identifiable {
        let id: UUID
        /// このページの写真・位置を当てたカード。
        let model: ShareCardModel
        /// 動画のページなら、その大きさと1コマ目。
        let video: (displaySize: CGSize, poster: UIImage?)?
    }

    let pages: [Page]
    @Binding var currentID: UUID?
    /// ページごとの位置。
    let position: (UUID) -> Binding<ShareCardPosition>
    @Binding var isInteracting: Bool
    var initialPosition: ShareCardPosition = .initial
    /// 見ているページで流す動画。
    let player: AVPlayer
    var isVideoPaused: Binding<Bool>? = nil

    /// プレビューの幅。ページの高さ(いちばん高いページに合わせる)を決めるのに使う。
    @State private var width: CGFloat = 0

    /// 1つのときのプレビュー(`ShareCardInteractivePreview`)と同じ上限。
    private static let maximumHeight: CGFloat = 440

    var body: some View {
        VStack(spacing: 8) {
            ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(pages) { page in
                        pageView(page)
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $currentID)
            .scrollIndicators(.hidden)
            // 形・文字を動かしている間はめくらない。
            .scrollDisabled(isInteracting)
            .frame(height: pageHeight)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
                let isFirstLayout = width == 0
                width = newWidth
                // 幅が決まる前はページを並べられず、初めに見せるページ(`currentID`)へ寄せられないので、幅が決まったら寄せ直す。
                if isFirstLayout, newWidth > 0, let currentID, currentID != pages.first?.id {
                    Task { @MainActor in proxy.scrollTo(currentID) }
                }
            }
            }
            pageDots
            ShareCardInteractivePreview.hint(isVideoSticker: currentPage?.model.isVideoSticker ?? false)
        }
    }

    private var currentPage: Page? {
        pages.first { $0.id == currentID } ?? pages.first
    }

    /// いちばん高いページの高さ。縦横比の違う写真・動画が混ざっても、めくるたびに下の選択肢が上下しないようにそろえる。
    private var pageHeight: CGFloat {
        // 幅が決まるまでは上限の高さにしておく(1ptで組むと、外側のスクロールの位置がずれる)。
        guard width > 0 else { return Self.maximumHeight }
        let heights = pages.map { page -> CGFloat in
            let aspectRatio = aspectRatio(of: page)
            return min(Self.maximumHeight, width / max(aspectRatio, 0.01))
        }
        return max(heights.max() ?? Self.maximumHeight, 1)
    }

    private func aspectRatio(of page: Page) -> CGFloat {
        if page.model.isVideoSticker, let video = page.video {
            return video.displaySize.width / max(video.displaySize.height, 1)
        }
        let cardSize = page.model.size.pointSize
        return cardSize.width / cardSize.height
    }

    private func pageView(_ page: Page) -> some View {
        let isCurrent = page.id == (currentID ?? pages.first?.id)
        return ShareCardInteractivePreview(
            model: page.model, rendered: nil, size: page.model.size, position: position(page.id), isInteracting: $isInteracting,
            initialPosition: initialPosition,
            video: page.video.map { (player: isCurrent ? player : nil, poster: $0.poster, displaySize: $0.displaySize) },
            isVideoPaused: isCurrent ? isVideoPaused : nil,
            onPageSwipe: { step in movePage(by: step) },
            showsHint: false
        )
        // 縦の真ん中にそろえる(低いページの上下は空ける)。
        .frame(maxHeight: .infinity)
    }

    /// 隣のページへめくる。端ではめくらない。
    private func movePage(by step: Int) {
        guard let index = pages.firstIndex(where: { $0.id == currentPage?.id }) else { return }
        let next = index + step
        guard pages.indices.contains(next) else { return }
        withAnimation(.snappy) { currentID = pages[next].id }
    }

    /// 今どのページかを示す点。押すとそのページへめくる。
    private var pageDots: some View {
        HStack(spacing: 8) {
            ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                let isCurrent = page.id == currentPage?.id
                Button {
                    withAnimation(.snappy) { currentID = page.id }
                } label: {
                    Circle()
                        .fill(isCurrent ? Pop.theme : Pop.muted.opacity(0.35))
                        .frame(width: 8, height: 8)
                        .padding(4)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(index + 1)つ目")
                .accessibilityAddTraits(isCurrent ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(pages.count)つのうち\((pages.firstIndex { $0.id == currentPage?.id } ?? 0) + 1)つ目")
    }
}

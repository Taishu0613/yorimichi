import SwiftUI

/// 初めての都道府県に入ったときだけ、市区町村を記録する前に割り込んで見せる特別感のあるシート。
/// 背景を水色にするのはMapScreen側の`.presentationBackground`で行い、ここは中身だけを持つ。
/// 要素を1つずつ間を置いて出す「儀式感」のある演出にして、都道府県という単位の大きさを体験としても伝える。
struct PrefectureFirstVisitSheet: View {
    let prefectureName: String
    let townName: String
    let recordTown: () -> Void
    let confirm: () -> Void
    let deferVisit: () -> Void
    /// 測った高さ。提示側がシートの高さに使う。
    @Binding var height: CGFloat

    @State private var showsIcon = false
    @State private var showsTitle = false
    @State private var showsSubtitle = false
    @State private var showsButton = false
    /// Wikipediaの代表画像。取得は本体の`.task`で非同期に行い、揃ったときだけ帯を差し込む。
    @State private var images = FirstVisitImages()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        FirstVisitSheetLayout(height: $height) {
            VStack(spacing: 20) {
                ZStack {
                    if !reduceMotion {
                        ParticleBurstView(
                            trigger: showsIcon, symbol: "sparkle", color: .blue,
                            count: 14, distanceRange: 40...84, sizeRange: 10...18
                        )
                    }
                    Image(systemName: "sparkles")
                        .font(.system(size: 52))
                        .foregroundStyle(
                            LinearGradient(colors: [.blue, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        // symbolEffect(.bounce)は下のscaleEffect/opacityのspringと同じ「ポンと出る」動きを
                        // 二重に(グラデーション付きベクターの再描画で)行っていただけなので外す。
                        // 見た目はspringだけでほぼ変わらず、モーションの負荷だけ下がる。
                        .scaleEffect(showsIcon ? 1 : 0.3)
                        .opacity(showsIcon ? 1 : 0)
                }
                .frame(height: 70)
                VStack(spacing: 6) {
                    Text("初めての都道府県です！")
                        .font(.system(.title2, weight: .black))
                        .scaleEffect(showsTitle ? 1 : 0.7)
                        .opacity(showsTitle ? 1 : 0)
                    Text("\(townName)を記録すると、\(prefectureName)も訪問済みになります。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .opacity(showsSubtitle ? 1 : 0)
                }
                let imageURLs = images.visibleURLs(for: prefectureName)
                if !imageURLs.isEmpty {
                    WikipediaImageStrip(urls: imageURLs)
                }
            }
        } actions: {
            VStack(spacing: 4) {
                Button(action: recordTown) {
                    Label("\(townName)を記録する", systemImage: "checkmark.seal.fill")
                        .frame(maxWidth: .infinity)
                }
                .popPrimaryButton()
                Button("\(prefectureName)から順に記録する", action: confirm)
                    .frame(minHeight: 44)
                Button("今は記録しない", action: deferVisit)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
            }
            .opacity(showsButton ? 1 : 0)
            .offset(y: showsButton ? 0 : 12)
        }
        .onAppear {
            guard !reduceMotion else {
                showsIcon = true
                showsTitle = true
                showsSubtitle = true
                showsButton = true
                return
            }
            // アイコン→タイトル→サブタイトル→ボタンの順に少しずつ間を置いて見せる「儀式感」の演出。
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { showsIcon = true }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.18)) { showsTitle = true }
            withAnimation(.easeOut(duration: 0.3).delay(0.3)) { showsSubtitle = true }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75).delay(0.4)) { showsButton = true }
        }
        .task(id: prefectureName) {
            guard !Task.isCancelled else { return }
            let request = images.begin(for: prefectureName)
            let urls = await WikipediaImageService.shared.images(prefectureName: prefectureName)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { images.finish(urls, request: request) }
        }
    }
}

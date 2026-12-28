import os
import SwiftUI

/// 星形パーティクルが放射状に飛び散って消える、収集演出の使い回しパーツ。
/// 個々のパーティクルの角度・距離・大きさは初回表示時に1度だけ抽選し、以後は`trigger`の
/// true/falseだけで飛散させる(抽選をやり直さない)。
struct ParticleBurstView: View {
    let trigger: Bool
    let symbol: String
    let color: Color
    let count: Int
    var distanceRange: ClosedRange<CGFloat> = 30...55
    var sizeRange: ClosedRange<CGFloat> = 8...14

    private struct Particle: Identifiable {
        let id = UUID()
        let angle: Double
        let distance: CGFloat
        let size: CGFloat
        let rotation: Double
    }

    // @State(参照的に安定)にせず単なるletにすると、親の再描画のたびにこの構造体のinitが再実行され、
    // Particle.id(UUID)が毎回変わってしまう。ForEachはidで要素を追跡するため、trigger切り替え前後で
    // 「同じ星が移動する」のではなく「全く別の星に差し替わる」と解釈され、アニメーションが成立しない。
    // @Stateにしてビューの同一性に紐づけつつ、initで初期値を即座に確定させて競合(onAppear時点でまだ
    // 空配列という状態)も同時に防ぐ。
    @State private var particles: [Particle]

    init(
        trigger: Bool, symbol: String, color: Color, count: Int,
        distanceRange: ClosedRange<CGFloat> = 30...55, sizeRange: ClosedRange<CGFloat> = 8...14
    ) {
        self.trigger = trigger
        self.symbol = symbol
        self.color = color
        self.count = count
        self.distanceRange = distanceRange
        self.sizeRange = sizeRange
        _particles = State(initialValue: (0..<count).map { _ in
            Particle(
                angle: .random(in: 0..<(2 * .pi)),
                distance: .random(in: distanceRange),
                size: .random(in: sizeRange),
                rotation: .random(in: -140...140)
            )
        })
    }

    var body: some View {
        ZStack {
            ForEach(particles) { particle in
                Image(systemName: symbol)
                    .font(.system(size: particle.size))
                    .foregroundStyle(color)
                    .rotationEffect(.degrees(trigger ? particle.rotation : 0))
                    .offset(
                        x: trigger ? cos(particle.angle) * particle.distance : 0,
                        y: trigger ? sin(particle.angle) * particle.distance : 0
                    )
                    .opacity(trigger ? 0 : 1)
                    .scaleEffect(trigger ? 0.3 : 1)
            }
        }
        // 呼び出し元(各FirstVisitSheet)はshowsIcon等をwithAnimation(.spring(...))で
        // 包んでいるため、ここを.animation(_:value:)にすると祖先の明示的トランザクションに上書きされて
        // 無視されてしまう(アイコンのspringの速さでしかパーティクルが動かない/一瞬で終わる)。
        // .transactionでこの部分木のアニメーションを強制的に差し替え、狙った弾け方の速さを確実に反映させる。
        .transaction { transaction in
            guard !transaction.disablesAnimations else { return }
            transaction.animation = .easeOut(duration: 0.75)
        }
        // 最大16個のSF Symbolがそれぞれoffset/rotation/opacity/scaleを同時に動かすため、
        // レイヤーごとに描画すると重ねの多い儀式シートでモーションが重くなる。
        // .drawingGroupで1枚のテクスチャに事前合成し、GPU側の1回の描画に潰すことで負荷を下げる。
        .drawingGroup()
        .accessibilityHidden(true)
    }
}

/// 画面の切り替え直後は新しい task が始まる前にも描画されるため、表示時にも対象を照合する。
struct FirstVisitImages {
    private var area: String?
    private var generation = 0
    private var urls: [URL] = []
    private var isFinished = false

    mutating func begin(for area: String?) -> Int {
        generation += 1
        if self.area != area {
            urls = []
            isFinished = false
        }
        self.area = area
        return generation
    }

    mutating func finish(_ urls: [URL], request: Int) {
        // 同じ地域へ戻った後に、前のリクエストの結果が届いた場合も破棄する。
        guard !Task.isCancelled, request == generation else { return }
        self.urls = urls
        isFinished = true
    }

    /// 写真を探している間か。取得が始まる前の最初の描画も含める。
    func isPending(for area: String?) -> Bool {
        guard let area else { return false }
        return self.area != area || !isFinished
    }

    func visibleURLs(for area: String?) -> [URL] {
        guard let area, self.area == area else { return [] }
        return urls
    }
}

/// 初訪問の誘い・お祝いのシートの骨組み。中身だけをスクロールさせ、記録・閉じるなどの操作は下に留める。
///
/// 写真が後から届いて中身が伸びても、iPadのように高さを選べないシートでも、操作が画面の下に隠れないようにする。
/// 測った高さは`height`に書き、提示側が`.presentationDetents`に使う。
struct FirstVisitSheetLayout<Content: View, Actions: View>: View {
    @Binding var height: CGFloat
    @ViewBuilder let content: Content
    @ViewBuilder let actions: Actions

    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var contentHeight: CGFloat = 0
    @State private var actionsHeight: CGFloat = 0

    /// 大きな文字では操作だけで画面が埋まるため、留めずに中身と一緒に送る。
    private var pinsActions: Bool { !typeSize.isAccessibilitySize }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                content
                    .padding(.horizontal, 24)
                    .padding(.top, 36)
                    .padding(.bottom, 20)
                if !pinsActions { paddedActions }
            }
            .frame(maxWidth: .infinity)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if pinsActions {
                paddedActions
                    .background(Pop.paper)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { actionsHeight = $0 }
            }
        }
        .onChange(of: contentHeight + (pinsActions ? actionsHeight : 0)) { _, total in
            height = total
        }
    }

    private var paddedActions: some View {
        actions
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
    }
}

/// Wikipediaから探した代表画像を横並びで見せる帯。URLを受け取って描くだけの部品で、取得は持たない。
///
/// 写真を探している間は`WikipediaImageStrip.placeholder`で同じ高さを空けておくと、届いたときに下の要素が動かない。
/// 取得(`.task`)を帯自身に持たせて「画像が無ければ何も描かない」構造にすると、SwiftUIでは中身が
/// 空の`Group`に付けた`.task`が一切実行されず、永遠に画像が取れないという自己矛盾に陥る。
/// そのため取得は常に存在するシート本体側で行い、URLが揃ったときだけこの帯を差し込む。
struct WikipediaImageStrip: View {
    let urls: [URL]

    /// 帯の高さ。画像の到着前から場所を確保したいシート(JapanFirstVisitSheet)からも参照する。
    static let imageHeight: CGFloat = 92

    /// 写真を探している間の枠。
    static var placeholder: some View {
        HStack(spacing: 8) {
            ForEach(0..<TownSpotPhotos.count, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 12).fill(Pop.themeTint)
            }
        }
        .frame(height: imageHeight)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WAGhack", category: "WikipediaImage")

    var body: some View {
        HStack(spacing: 8) {
            ForEach(urls, id: \.self) { url in
                // 画像はダウンロード完了のタイミングがばらばらで、そのまま出すと1枚ずつパッと切り替わって
                // 目立つため、読み込み状態の変化にアニメーションを乗せて写真だけをフェードインさせる。
                // Color.clearに重ねるのは、横長の写真の幅で帯とシート全体が押し広げられないようにするため。
                Color.clear
                    .overlay {
                        AsyncImage(url: url, transaction: Transaction(animation: .easeOut(duration: 0.4))) { phase in
                            switch phase {
                            case .success(let image):
                                image.resizable().scaledToFill()
                                    .transition(.opacity)
                            case .failure(let error):
                                // 読み込み失敗は枠ごと透明にして目立たせないが、原因は追えるよう残す。
                                let _ = Self.logger.error("画像の読み込み失敗 \(url.absoluteString, privacy: .public): \(error.localizedDescription, privacy: .public)")
                                Color.clear
                            default:
                                Color.clear
                            }
                        }
                    }
                    .frame(height: Self.imageHeight)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
        }
        .transition(.opacity)
    }
}

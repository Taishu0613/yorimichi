import SwiftUI

/// 都道府県よりさらに上位の「日本」という国そのものを記録する、アプリ全体の導入儀式。
/// 新規・既存ユーザーとも、まだ見ていなければ最初に現在地を取得して地図をそこへ動かし終えた後に、
/// 都道府県・市区町村どちらの初訪問儀式よりも先に一度だけ挟む(表示可否はMapScreen側で
/// バージョンに依存しないUserDefaultsフラグとして管理し、チュートリアルの表示有無とは独立させる)。
struct JapanFirstVisitSheet: View {
    let locationIssue: LocationAccessIssue?
    let confirm: () -> Void

    @State private var showsIcon = false
    @State private var showsTitle = false
    @State private var showsSubtitle = false
    @State private var showsButton = false
    /// 富士山・伏見稲荷・東京の3枚で「日本」を象徴させる。都道府県版と違い検索結果任せにはせず、
    /// 季節外れの富士山や鳥居の写っていない京都府庁写真などが出ないよう、事前に確認した
    /// ファイルを`curatedImage`で直接指定する(この儀式は表示箇所が1つしかなく、狙った絵を
    /// 確実に出す価値がある)。
    @State private var imageURLs: [URL] = []
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 位置情報の案内時は写真と副題を省き、同じ高さを使う。
    /// シートの固定の高さ。画像の帯の場所を最初から確保しているため、画像の到着で変わらない。
    /// 標準の文字サイズで、幅375〜440ptのどのiPhoneでも内容がちょうど収まる実測値(副題は1行に収まる)。
    /// 文字サイズを大きくしてこれを超えた分は、本体のScrollViewでスクロールできる。
    /// 余白・文言・要素を変えたら、UIHostingController.sizeThatFitsで測り直してこの値も更新すること。
    static let presentationHeight: CGFloat = 384

    /// シートの提示アニメーション(約0.4秒)の最中に文字をバネで動かすと、シートの移動と重なって
    /// カクついて見えるため、提示がほぼ終わってから登場演出を始める。提示の終わり際はシートの動きが
    /// 小さいので、完全に止まるまでは待たない(待ち切ると儀式全体が間延びして見えるため)。
    private static let entranceStartDelay: Duration = .milliseconds(250)
    /// 写真の帯を差し込むまでの待ち時間(最後のボタンのdelay 0.25秒 + springの動きが大きい前半分)。
    /// 帯の差し込みで画像のデコードが始まるため演出と重ねたくないが、springが完全に収束するまで
    /// 待つと写真だけ遅れて見えるので、目立つ動きが終わった時点で差し込む。
    private static let entranceDuration: Duration = .milliseconds(450)

    var body: some View {
        ScrollView {
            content
        }
        // 標準の文字サイズでは収まるのでスクロールさせず、収まらない時だけスクロールを有効にする。
        .scrollBounceBehavior(.basedOnSize)
        // アイコン周りのパーティクルはアイコンの枠の外まで飛び散るため、ScrollViewの境界で切り取らない。
        .scrollClipDisabled()
    }

    private var content: some View {
        VStack(spacing: locationIssue == nil ? 20 : 12) {
            ZStack {
                if !reduceMotion && locationIssue == nil {
                    ParticleBurstView(
                        trigger: showsIcon, symbol: "sparkle", color: .red,
                        count: 16, distanceRange: 44...90, sizeRange: 10...18
                    )
                }
                // 国そのものを記録する儀式なので、国旗の絵文字をそのままアイコンにする。
                // 1文字のグリフで多層の合成が無いため、以前の円の意匠で必要だったdrawingGroupは付けない。
                Text("🇯🇵")
                    .font(.system(size: locationIssue == nil ? 56 : 36))
                    // 直後のタイトル「日本」と読み上げが重複するため、装飾として扱う。
                    .accessibilityHidden(true)
                    .scaleEffect(showsIcon ? 1 : 0.3)
                    .opacity(showsIcon ? 1 : 0)
            }
            .frame(height: locationIssue == nil ? 70 : 42)
            VStack(spacing: 6) {
                Text("日本")
                    .font(.system(.title2, weight: .black))
                    .scaleEffect(showsTitle ? 1 : 0.7)
                    .opacity(showsTitle ? 1 : 0)
                if locationIssue == nil {
                    Text("ようこそ美しい日本へ。よりみちをはじめましょう")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .opacity(showsSubtitle ? 1 : 0)
                }
            }
            if let locationIssue {
                LocationAccessGuide(issue: locationIssue)
            } else {
                // 画像が届く前から帯の高さを確保しておく。後から差し込んで伸ばすとシートの高さも
                // 変える必要があり、表示中にシートが動いて重くなるため(presentationHeightはこの確保が前提)。
                // 取得に失敗した場合は、この高さの余白だけが残る。
                ZStack {
                    if !imageURLs.isEmpty {
                        WikipediaImageStrip(urls: imageURLs)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: WikipediaImageStrip.imageHeight)
            }
            Button(action: confirm) {
                Label("日本を記録する", systemImage: "checkmark.seal.fill")
                    .frame(maxWidth: .infinity)
            }
            .popPrimaryButton()
            .opacity(showsButton ? 1 : 0)
            .offset(y: showsButton ? 0 : 12)
        }
        .padding(24)
        .padding(.top, 12)
        .frame(maxWidth: .infinity)
        .task(id: locationIssue) {
            guard !Task.isCancelled else { return }
            guard locationIssue == nil else {
                // 設定で許可して戻ったときにだけ、写真の取得を始める。
                showsIcon = true
                showsTitle = true
                showsSubtitle = true
                showsButton = true
                return
            }
            // 画像URLの取得(軽い通信)だけは先に並行して始めておき、画像が出るまでの待ち時間を増やさない。
            // めっちゃ雪の降った富士山、鳥居が映える伏見稲荷、東京の大都市感が伝わる上空写真、
            // の3枚を狙って選定済み(Wikimedia Commonsで実在確認済みのファイル名)。
            async let fuji = WikipediaImageService.shared.curatedImage(
                fileTitle: "冬日晴空下的富士山_Fuji_Mountain_under_winter_blue_sky.jpg"
            )
            async let inari = WikipediaImageService.shared.curatedImage(
                fileTitle: "Fushimi Inari-taisha senbon-torii, August 2019.jpg"
            )
            async let tokyo = WikipediaImageService.shared.curatedImage(
                fileTitle: "Aerial view of tokyo skytree.jpg"
            )
            await playEntranceAnimation()
            guard !Task.isCancelled else { return }
            let results = await [fuji, inari, tokyo]
            guard !Task.isCancelled else { return }
            // 帯を差し込むと画像本体のダウンロードとデコードが始まり重いため、登場演出が終わってから差し込む。
            withAnimation(.easeOut(duration: 0.3)) { imageURLs = results.compactMap { $0 } }
        }
    }

    /// アイコン→タイトル→サブタイトル→ボタンの順に出す登場演出。演出が落ち着くまで待ってから戻る。
    private func playEntranceAnimation() async {
        guard !reduceMotion else {
            showsIcon = true
            showsTitle = true
            showsSubtitle = true
            showsButton = true
            return
        }
        // 開始を遅らせるのはwithAnimationの.delayではなくsleepで行う。ParticleBurstViewは.transactionで
        // アニメーションを差し替えるためdelayが消え、アイコンより先にパーティクルだけが弾けてしまう。
        try? await Task.sleep(for: Self.entranceStartDelay)
        guard !Task.isCancelled else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { showsIcon = true }
        // 1つずつ出す順番は残しつつ、間隔は「順に出た」と分かる最小限にする(間隔が長いと待たされて見える)。
        withAnimation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.1)) { showsTitle = true }
        withAnimation(.easeOut(duration: 0.3).delay(0.18)) { showsSubtitle = true }
        withAnimation(.spring(response: 0.4, dampingFraction: 0.75).delay(0.25)) { showsButton = true }
        try? await Task.sleep(for: Self.entranceDuration)
    }
}

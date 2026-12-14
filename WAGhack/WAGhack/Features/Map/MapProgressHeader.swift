import SwiftUI

/// 踏破率ヘッダーのページ。地図の塗り分け(市区町村のパズル / 都道府県の制覇率)もこれに連動するため、
/// ヘッダー自身ではなく`MapScreen`が所有する。
///
/// `@AppStorage`に保存するためString型のrawValueを持つ。rawValueを変えると保存済みの選択が失われるので変えないこと。
enum MapProgressPage: String, CaseIterable {
    /// 現在地の都道府県内の市区町村踏破率。地図は市区町村のピースで塗る。
    case municipalities
    /// 全国の都道府県制覇率。地図は都道府県ごとに市区町村踏破率の濃さで塗る。
    case prefectures

    /// ヘッダー上部のセグメントに出す名前。
    var title: String {
        switch self {
        case .municipalities: "市区町村"
        case .prefectures: "都道府県"
        }
    }
}

struct MapProgressHeader: View {
    let prefecture: PrefectureExploration?
    let summary: ExplorationSummary
    /// 市区町村ページに添える、現在地の都道府県を市区町村に分けた地図。読み込み前はnil(枠だけ空けておく)。
    let prefectureMap: SilhouetteMap?
    /// 全国ページに添える日本地図。読み込み前はnil。
    let japanMap: SilhouetteMap?
    /// 切り替えの主な入口はカード上部のセグメント。横スワイプとページドットだけでは、
    /// 切り替えられること自体と、地図の塗り分けまで変わることが伝わらなかったため。
    /// TabView(.page)のスワイプも、慣れた人向けの近道として残している。
    @Binding var page: MapProgressPage
    /// 市区町村ページ(その都道府県内の市区町村踏破率)をタップした時。
    let showPrefecture: (PrefectureExploration) -> Void
    /// 全国ページ(都道府県の踏破率)をタップした時。
    let showNationwide: () -> Void

    private var canToggle: Bool { prefecture != nil }
    /// 日本地図で塗る都道府県。
    private var visitedPrefectureCodes: Set<String> {
        Set(summary.visitedPrefectures.map(\.code))
    }
    /// 都道府県の地図・日本地図を描く枠の一辺。カード(96pt)から上下の余白12ptずつを引いた72ptに、ゆとりを持って収まる大きさ。
    private static let silhouetteSize = SilhouetteMapStore.headerMapSize
    /// カードの高さのみを固定し、セグメントの分は含めない(セグメントはカードの外に別途置く)。
    private static let cardHeight: CGFloat = 96

    var body: some View {
        VStack(spacing: 6) {
            pagePicker
            TabView(selection: $page) {
                if let prefecture {
                    pageView(
                        title: "\(prefecture.name)  \(prefecture.progress.visited) / \(prefecture.progress.total) 市区町村",
                        progress: prefecture.progress,
                        unit: "市区町村",
                        tint: nil,
                        accessibilityHint: "タップで\(prefecture.name)の市区町村制覇率を開きます",
                        action: { showPrefecture(prefecture) }
                    ) {
                        if let prefectureMap {
                            // 塗りを踏破率の数字と一致させるため、踏破率と同じ訪問済みコードを使う。
                            SilhouetteMapView(map: prefectureMap, visitedCodes: prefecture.visitedCodes)
                        }
                    }
                    .tag(MapProgressPage.municipalities)
                }
                pageView(
                    title: "都道府県 \(summary.prefectureProgress.visited) / \(summary.prefectureProgress.total) ",
                    progress: summary.prefectureProgress,
                    unit: "都道府県",
                    tint: .cyan,
                    accessibilityHint: "タップで都道府県の制覇率を開きます",
                    action: showNationwide
                ) {
                    if let japanMap {
                        SilhouetteMapView(map: japanMap, visitedCodes: visitedPrefectureCodes)
                    }
                }
                .tag(MapProgressPage.prefectures)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: Self.cardHeight)
        }
        // 現在地の都道府県が不明な間に全国ページへ寄せるのは`MapScreen`側で行う(ここでpageへ書き込むと、
        // 起動直後に保存済みの選択が都道府県で上書きされてしまうため)。
        .sensoryFeedback(.selection, trigger: page)
    }

    /// 踏破率の単位(=地図の塗り分け)を選ぶセグメント。
    /// 現在地の都道府県が不明で市区町村ページが無い間も、ヘッダーの高さが変わって地図が揺れないよう
    /// 隠さずに無効化だけする。
    private var pagePicker: some View {
        Picker("踏破率の単位", selection: $page) {
            ForEach(MapProgressPage.allCases, id: \.self) { page in
                Text(page.title).tag(page)
            }
        }
        .pickerStyle(.segmented)
        // 標準の溝はほぼ透明で、地図の文字と重なって未選択側が読めないため、カードと同じガラスを敷く。
        .glassEffect(.regular, in: Capsule())
        .disabled(!canToggle)
        // カードと左右の端をそろえる(カードはページ間の隙間として左右6ptずつ内側に入っている)。
        .padding(.horizontal, 6)
    }

    private func pageView<Silhouette: View>(
        title: String,
        progress: ExplorationCount,
        unit: String,
        tint: Color?,
        accessibilityHint: String,
        action: @escaping () -> Void,
        @ViewBuilder silhouette: () -> Silhouette
    ) -> some View {
        // onTapGestureではなくButtonにして、VoiceOverからも「ボタン」として開けるようにする。
        // Buttonはドラッグを取り合わないので、TabViewの横スワイプによるページ切り替えはそのまま効く。
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(title)
                        .font(.subheadline.weight(.semibold))
                        // 右に形を置いた分だけ横幅が狭いので、長い県名でも2行にならず縮めて収める(カードの高さは固定のため)。
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    PopProgressBar(fraction: progress.fraction)
                        .accessibilityLabel("\(unit)踏破率")
                    Text("\(progress.percentageText) · \(progress.nextGoalText(unit: unit))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // 読み込み前も枠は確保しておき、形が現れたときに文字やバーの幅が変わって揺れないようにする。
                silhouette()
                    .frame(width: Self.silhouetteSize, height: Self.silhouetteSize)
                    .transition(.opacity)
            }
            .animation(.easeOut(duration: 0.25), value: prefectureMap != nil)
            .animation(.easeOut(duration: 0.25), value: japanMap != nil)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            // 都道府県制覇率(全国ページ)は市区町村ページと見分けがつくよう、ごく薄く水色にする。
            .glassEffect(tint.map { Glass.regular.tint($0.opacity(0.22)) } ?? .regular, in: RoundedRectangle(cornerRadius: 18))
            // 文字の無い余白部分も含め、見えているカードの形全体を押せる範囲にする。
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityHint(accessibilityHint)
        // ページ間に隙間を作り、スライド中にカードの角がTabViewの端でクリップされて見切れるのを防ぐ。
        .padding(.horizontal, 6)
    }
}

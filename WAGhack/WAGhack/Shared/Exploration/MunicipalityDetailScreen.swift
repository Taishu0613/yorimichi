import SwiftData
import SwiftUI
import TipKit

/// 市区町村の図鑑の1ページ。「その街の小さな旅行ガイド」として、街の写真とスタンプ→
/// この街でできること→読みもの(みどころと怪奇・都市伝説の切り替え)の順に並べる。見た目はRakugakiSNSと同じPOPな見た目(`Pop`)。
/// 行政区域コードのような事務的な情報は末尾に小さく置く。
///
/// 未訪問でも写真・スポット・豆知識を見られる。訪問の記録や地図の塗りは、ここからは変えない
/// (スポットを押したときはAppleマップ・Googleマップを開くだけ)。地図画面に依存しないので、どこから開いても同じ画面になる。
struct MunicipalityDetailScreen: View {
    let municipality: Municipality?
    let fallbackName: String
    /// 政令指定都市そのものを開いたときの区の訪問状況。渡されたら区の一覧を出す。
    var designatedCity: DesignatedCityExploration? = nil
    /// ロック画面で都市伝説を読んでいた人には、その続きが見える位置から始める。
    var opensLegend = false

    /// マップのシート内でだけ渡される。プレビューなど渡されない場所では形を出さない。
    @Environment(SilhouetteMapStore.self) private var silhouetteStore: SilhouetteMapStore?
    @Query private var savedPlaces: [SavedPlace]
    @State private var viewModel = MunicipalityDetailViewModel()
    /// 開いているシェア画面。
    @State private var presentedShare: DetailShare?
    /// ツールバーの「カードにする」を初めて見たか。ボタンを一度弾ませたら二度と弾ませない(TipKitが覚える)。
    /// 2.0からは本文の中に吹き出しを出さず、文字付きのボタンの動きだけで知らせる。
    private let shareCardTip = MunicipalityShareCardTip()
    /// 初めて見たときに、ボタンの絵を一度だけ弾ませる。
    @State private var shareButtonBounce = 0
    /// 右上の「カードにする」を絵だけに縮めているか(写真の枠より下まで読み進めたら縮める)。
    @State private var isShareEntryCollapsed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var didOpenLegend = false

    private static let readingID = "reading"

    /// 本文の面を写真に重ねる量。
    private static let overlap: CGFloat = 40

    /// 画面の左右の余白。カードのずらした影が端で切れないよう、影の分も含めて広めに取る。
    private static let horizontalPadding: CGFloat = 20

    private var displayName: String {
        municipality?.municipalityName ?? fallbackName
    }

    /// 形を描く市区町村のコード。政令指定都市は境界データに市そのものの形が無い(区の形だけ)ので描かない。
    private var silhouetteCode: String? {
        guard designatedCity == nil, silhouetteStore != nil else { return nil }
        return municipality?.code
    }

    /// 写真・スポットを探す対象。市区町村が分からない(住所だけの記録)ときは探さない。
    private var target: MunicipalityDetailTarget? {
        guard let municipality else { return nil }
        return MunicipalityDetailTarget(
            code: municipality.code,
            prefectureName: municipality.prefectureName,
            municipalityName: municipality.municipalityName,
            spotsJSON: municipality.spotsJSON
        )
    }

    /// この画面から開けるシェア画面。
    private enum DetailShare: Identifiable {
        /// 政令指定都市の区めぐりの地図。
        case cityMap(code: String)
        /// 市区町村のカード(初訪問・みどころ・都市伝説・この街でできること)。押した入口の種類を選んで開く。
        case municipality(initialKind: MunicipalityShareKind)

        var id: String {
            switch self {
            case .cityMap: "cityMap"
            case .municipality(let kind): "municipality-\(kind.rawValue)"
            }
        }
    }

    /// 豆知識・初訪問のカードに描く街。政令指定都市そのものは区を集めた地図にする。
    private var shareTarget: ShareMunicipalityTarget? {
        guard let municipality else { return nil }
        return ShareMunicipalityTarget(
            code: municipality.code,
            name: municipality.municipalityName,
            prefectureName: municipality.prefectureName,
            wardCodes: designatedCity.map { Set($0.wards.map(\.code)) }
        )
    }

    /// 市区町村のシェア画面に渡す材料。街が分からない(住所だけの記録)ときはnil。
    private var shareSubject: MunicipalityShareSubject? {
        guard let municipality, let shareTarget else { return nil }
        return MunicipalityShareSubject(target: shareTarget, isVisited: isVisited, municipality: municipality)
    }

    private var isVisited: Bool {
        if let designatedCity { return designatedCity.isVisited }
        guard let code = municipality?.code else { return false }
        return savedPlaces.contains { $0.municipality?.code == code }
    }

    var body: some View {
        ScrollViewReader { scroll in
            page.task {
                guard opensLegend, !didOpenLegend else { return }
                didOpenLegend = true
                // シートとスポットの高さが決まってから送る。
                try? await Task.sleep(for: .milliseconds(450))
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.4)) {
                    scroll.scrollTo(Self.readingID, anchor: UnitPoint(x: 0.5, y: 0.25))
                }
            }
        }
    }

    private var page: some View {
        ScrollView {
            VStack(spacing: 0) {
                if target != nil {
                    MunicipalityHeroView(
                        photos: viewModel.displayedPhotos,
                        silhouette: silhouette,
                        bottomInset: Self.overlap
                    )
                    .animation(.spring(duration: 0.35, bounce: 0.3), value: silhouette != nil)
                }
                details
                    .background(
                        Pop.paper,
                        in: UnevenRoundedRectangle(topLeadingRadius: 28, topTrailingRadius: 28, style: .continuous)
                    )
                    .overlay(alignment: .topTrailing) {
                        if let stampMark {
                            TownVisitStamp(mark: stampMark, silhouette: silhouette)
                                .padding(.trailing, 16)
                                .offset(y: -58)
                        }
                    }
                    .padding(.top, target == nil ? 0 : -Self.overlap)
            }
        }
        // 写真をナビゲーションバーの下まで広げる。写真のない画面は、見出しがバーに隠れないよう広げない。
        .ignoresSafeArea(.container, edges: target == nil ? [] : .top)
        .scrollEdgeEffectHidden(target != nil && !isShareEntryCollapsed, for: .top)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            MunicipalityShareEntryCollapse.isCollapsed(
                contentOffsetY: geometry.contentOffset.y, topInset: geometry.contentInsets.top,
                threshold: MunicipalityShareEntryCollapse.threshold(
                    hasHero: target != nil, heroHeight: MunicipalityHeroView.height - Self.overlap
                )
            )
        } action: { _, isCollapsed in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                isShareEntryCollapsed = isCollapsed
            }
        }
        .background(Pop.paper.ignoresSafeArea())
        // 読み進めたら面を敷き、街名が本文の切り替えや見出しと重なって見えないようにする。
        .toolbarBackground(Pop.paper, for: .navigationBar)
        .toolbarBackgroundVisibility(isShareEntryCollapsed ? .visible : .hidden, for: .navigationBar)
        .navigationTitle(displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // 写真の上では街名を重ねず、見出しが隠れてからバーに出す。
            ToolbarItem(placement: .principal) {
                Text(displayName)
                    .font(.headline)
                    .lineLimit(1)
                    .opacity(target == nil || isShareEntryCollapsed ? 1 : 0)
                    .accessibilityHidden(target != nil && !isShareEntryCollapsed)
            }
            ToolbarItem(placement: .topBarTrailing) { toolbarShareButton }
        }
        .sheet(item: $presentedShare) { share in
            switch share {
            case .cityMap(let code):
                ShareCardSheet(entry: .region(.designatedCity(code: code)), silhouetteStore: silhouetteStore)
            case .municipality(let initialKind):
                if let shareSubject {
                    ShareCardSheet(entry: .town(shareSubject, initialKind: initialKind))
                }
            }
        }
        .task(id: silhouetteCode) {
            guard let silhouetteCode else { return }
            await silhouetteStore?.loadMunicipalityMapIfNeeded(code: silhouetteCode)
        }
        .task(id: target) {
            guard let target else { return }
            await viewModel.load(target)
        }
        // 「すべて見る」で増えた行の写真を取る。閉じたときに走っても、取得済みは飛ばすので問い合わせは増えない。
        .task(id: viewModel.isShowingAllSpots) {
            await viewModel.loadVisibleSpotPhotos()
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 24) {
            header

            if let target {
                YorimichiSpotSection(
                    state: viewModel.spotState,
                    visibleSpots: viewModel.visibleSpots,
                    photos: viewModel.spotPhotos,
                    areaName: target.areaName,
                    sideInset: Self.horizontalPadding,
                    isShowingAll: $viewModel.isShowingAllSpots
                )
            }

            if !highlights.isEmpty || legend != nil {
                TownReadingCard(highlights: highlights, legend: legend, opensLegend: opensLegend)
                    .id(Self.readingID)
            }

            if let designatedCity {
                WardsCard(city: designatedCity)
            }

            let photos = viewModel.displayedPhotos
            if !photos.isEmpty {
                PhotoCreditsCard(photos: photos)
            }

            if let code = municipality?.code, !code.isEmpty {
                Text("行政区域コード \(code)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Pop.muted)
                    .frame(maxWidth: .infinity)
                    .textSelection(.enabled)
            }
        }
        .padding(.horizontal, Self.horizontalPadding)
        .padding(.top, 18)
        .padding(.bottom, 32)
    }

    private var highlights: String { municipality?.famousThingsTrivia ?? "" }

    /// マスタには「有名な話はありません」という文も入っている。その街では切り替えを出さない。
    private var legend: String? {
        guard let story = municipality?.historyTrivia, TriviaShareCardContent.isShareableLegend(story) else { return nil }
        return story
    }

    private var silhouette: SilhouetteMap? {
        silhouetteCode.flatMap { silhouetteStore?.municipalityMaps[$0] }
    }

    private var record: SavedPlace? {
        guard designatedCity == nil, let code = municipality?.code else { return nil }
        return savedPlaces.first { $0.municipality?.code == code }
    }

    /// 政令指定都市は区ごとに記録するので、市の画面には1つの日付を押さない。
    /// まだの街で写真がないときは、枠に形を大きく描いているので重ねない。
    private var stampMark: TownVisitStamp.Mark? {
        guard designatedCity == nil, target != nil else { return nil }
        if let record { return .visited(record.firstVisitedAt) }
        return viewModel.displayedPhotos.isEmpty ? nil : .waiting
    }

    /// ツールバーの共有ボタン(図鑑のシェアの入口はここ1つ。1.8.0 (6)で見出しごとのボタンは無くした)。
    /// 市区町村のカード(訪れた街は初訪問、まだなら出せる最初の豆知識を選んで開く。種類はシェア画面で切り替えられる)と、
    /// 政令指定都市は区めぐりの地図をシェアできる。両方あるときはメニューで選ぶ。
    ///
    /// 「画像のカードを作る」ことが伝わるよう、共有の矢印ではなくカードの絵に「カードにする」を添え(1.8.0 (7))、
    /// 写真の上でも読める透明なガラスのボタンにする(2.0で塗りから変更。写真とスタンプを主役にするため)。読み進めたら絵だけに縮める。初めて見たときだけ弾ませる。
    @ViewBuilder
    private var toolbarShareButton: some View {
        let initialKind = shareSubject?.initialKind(preferred: .firstVisit)
        if let initialKind, let designatedCity {
            Menu {
                Button(
                    initialKind == .firstVisit ? "初訪問のカード" : "\(designatedCity.name)のカード",
                    systemImage: initialKind == .firstVisit ? "sparkles" : "rectangle.portrait.on.rectangle.portrait"
                ) {
                    presentShare(.municipality(initialKind: initialKind))
                }
                Button("\(designatedCity.name)の地図", systemImage: "map") { presentShare(.cityMap(code: designatedCity.code)) }
            } label: {
                shareCardLabel
            }
            .onAppear(perform: bounceIfTipShows)
        } else if let initialKind {
            Button {
                presentShare(.municipality(initialKind: initialKind))
            } label: {
                shareCardLabel
            }
            .onAppear(perform: bounceIfTipShows)
        } else if let designatedCity {
            // 区めぐりの進み具合を見ている政令指定都市の画面にだけ、その市の地図をシェアする入口を置く。
            Button("\(designatedCity.name)の地図をシェア", systemImage: "square.and.arrow.up") {
                presentedShare = .cityMap(code: designatedCity.code)
            }
        }
    }

    private var shareCardLabel: some View {
        MunicipalityShareEntryLabel(isCollapsed: isShareEntryCollapsed, bounceTrigger: shareButtonBounce)
    }

    private func presentShare(_ share: DetailShare) {
        shareCardTip.invalidate(reason: .actionPerformed)
        presentedShare = share
    }

    /// 初めて見たときだけ、ボタンを弾ませて目を引く。
    private func bounceIfTipShows() {
        guard shareCardTip.shouldDisplay else { return }
        shareButtonBounce += 1
        shareCardTip.invalidate(reason: .displayCountExceeded)
    }

    /// 都道府県と訪問の状態のピル、蛍光ペンを引いた市区町村名。初訪問日は右上のスタンプに出す。
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { pills }
                VStack(alignment: .leading, spacing: 6) { pills }
            }
            .padding(.trailing, stampMark == nil ? 0 : TownVisitStamp.size)
            MarkerHeading(displayName, size: 34)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([municipality?.prefectureName, displayName, visitText].compactMap { $0 }.joined(separator: "、"))
        .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder
    private var pills: some View {
        if let prefectureName = municipality?.prefectureName, !prefectureName.isEmpty {
            PopPill(text: prefectureName, systemImage: "mappin", fill: Pop.themeSoft)
        }
        if let designatedCity, designatedCity.isVisited {
            // 区を特定できない古い記録だけの市は、0区と出さない。
            let count = designatedCity.progress
            PopPill(text: count.visited > 0 ? "\(count.visited) / \(count.total) 区" : "訪問済み", systemImage: "checkmark")
        } else if let record {
            PopPill(text: Self.countText(firstVisitedAt: record.firstVisitedAt, visitCount: record.visitCount), systemImage: "checkmark")
        } else {
            Text("まだ訪れていない")
                .font(.caption.weight(.heavy))
                .foregroundStyle(Pop.ink)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .overlay { Capsule().strokeBorder(Pop.theme, style: StrokeStyle(lineWidth: 1.4, dash: [4, 3])) }
        }
    }

    private var visitText: String {
        if let designatedCity, designatedCity.progress.visited > 0 {
            return "\(designatedCity.progress.total)区のうち\(designatedCity.progress.visited)区を訪問済み"
        }
        guard let record else { return isVisited ? "訪問済み" : "まだ訪れていない" }
        return Self.historyText(firstVisitedAt: record.firstVisitedAt, visitCount: record.visitCount)
    }

    static func countText(firstVisitedAt: Date?, visitCount: Int?) -> String {
        "\(visitCount ?? 1)回" + (firstVisitedAt == nil ? "以上訪問" : "訪問")
    }

    /// 旧版の記録は初訪問日を持たず、回数は確かめられる下限なので「以上」を添える(`SavedPlace`の注記と同じ扱い)。
    static func historyText(firstVisitedAt: Date?, visitCount: Int?) -> String {
        let count = visitCount ?? 1
        guard let firstVisitedAt else { return "訪問 \(count)回以上(初訪問日は以前の記録のため不明)" }
        let date = firstVisitedAt.formatted(.dateTime.year().month().day())
        return "初訪問 \(date)・訪問 \(count)回"
    }
}

/// みどころ・怪奇・都市伝説の読みものカード。未訪問の街の誘いシート(`InvitationTriviaPager`)で使う。図鑑は`TownReadingCard`。
struct TriviaCard: View {
    enum Style {
        case highlights
        case legend

        var title: String {
            switch self {
            case .highlights: "みどころ"
            case .legend: "怪奇・都市伝説"
            }
        }

        var systemImage: String {
            switch self {
            case .highlights: "sparkles"
            case .legend: "moon.stars.fill"
            }
        }

        /// みどころは白いカード、怪奇・都市伝説は夜色のカードにして、読む前から雰囲気を分ける。
        var cardFill: Color {
            switch self {
            case .highlights: Pop.card
            case .legend: Pop.night
            }
        }

        var shadow: Color {
            switch self {
            case .highlights: Pop.yellow.opacity(0.7)
            case .legend: Pop.legend.opacity(0.6)
            }
        }

        var text: Color {
            switch self {
            case .highlights: Pop.ink
            case .legend: Pop.onNight
            }
        }

        var iconFill: Color {
            switch self {
            case .highlights: Pop.yellow
            case .legend: Pop.legend
            }
        }

        var marker: Color {
            switch self {
            case .highlights: Pop.yellow
            case .legend: Pop.legend
            }
        }

        /// 藍色の丸の上では濃い字が読みにくいので、怪奇・都市伝説だけアイコンを白にする。
        var iconForeground: Color {
            switch self {
            case .highlights: Pop.inkOnAccent
            case .legend: .white
            }
        }
    }

    let style: Style
    let content: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                PopIconBadge(systemImage: style.systemImage, fill: style.iconFill, foreground: style.iconForeground, size: 30)
                MarkerHeading(style.title, size: 18, marker: style.marker, foreground: style.text)
            }
            // シートはカードの高さから全体の高さを決めるので、開閉させず全文を見せる。
            Text(content)
                .font(.subheadline)
                .lineSpacing(4)
                .foregroundStyle(style.text)
                // 横に並べたとき、短い方のカードも長い方と同じ高さまで伸ばしてそろえる。
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: .infinity, alignment: .topLeading)
                .textSelection(.enabled)
        }
        .padding(14)
        .popCard(fill: style.cardFill, shadow: style.shadow)
        .accessibilityElement(children: .contain)
    }
}

/// 政令指定都市の区の訪問状況。訪れた区はミントのピル、まだの区は点線のピルで並べる。
private struct WardsCard: View {
    let city: DesignatedCityExploration

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                PopIconBadge(systemImage: city.isComplete ? "crown.fill" : "building.columns.fill", fill: Pop.themeSoft)
                MarkerHeading("区めぐり", marker: Pop.themeSoft)
                Spacer(minLength: 8)
                PopPill(text: "\(city.progress.visited) / \(city.progress.total) 区", fill: Pop.yellow)
                    .monospacedDigit()
            }
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(city.wards) { ward in
                    WardChip(name: ward.name, isVisited: city.visitedWardCodes.contains(ward.code))
                }
            }
        }
        .padding(18)
        .popCard()
        .accessibilityElement(children: .contain)
    }
}

private struct WardChip: View {
    let name: String
    let isVisited: Bool

    var body: some View {
        let shape = Capsule()
        HStack(spacing: 4) {
            Image(systemName: isVisited ? "checkmark" : "circle.dashed")
                .font(.caption2.weight(.heavy))
                .accessibilityHidden(true)
            Text(name)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .font(.subheadline.weight(.bold))
        .foregroundStyle(isVisited ? Pop.inkOnAccent : Pop.muted)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .padding(.horizontal, 6)
        .background(isVisited ? Pop.themeSoft : Color.clear, in: shape)
        .overlay {
            if isVisited {
                shape.stroke(Pop.border, lineWidth: Pop.borderWidth)
            } else {
                shape.stroke(Pop.muted, style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityValue(isVisited ? "訪問済み" : "未訪問")
    }
}

/// 図鑑の「カードにしてシェア」を初めて見たときの案内。チュートリアル中は図鑑が開かないので出ない。
struct MunicipalityShareCardTip: Tip {
    var title: Text { Text("この街をカードにしてシェアできます") }
    var image: Image? { Image(systemName: "photo.on.rectangle.angled") }
}

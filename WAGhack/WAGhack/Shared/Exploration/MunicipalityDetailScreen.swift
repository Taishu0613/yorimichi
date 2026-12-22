import SwiftData
import SwiftUI
import TipKit

/// 市区町村の図鑑の1ページ。「その街の小さな旅行ガイド」として、街の写真→この街でできること→
/// 読みものの「みどころ」「怪奇・都市伝説」の順に並べる。見た目はRakugakiSNSと同じPOPな見た目(`Pop`)。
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
    /// ツールバーの「カードにしてシェア」を初めて見たときの案内。押すか閉じるかしたら二度と出さない(TipKitが覚える)。
    private let shareCardTip = MunicipalityShareCardTip()
    /// 案内を出すときに、ボタンの絵を一度だけ弾ませる。
    @State private var shareButtonBounce = 0
    /// 右上の「カードにする」を絵だけに縮めているか(写真の枠より下まで読み進めたら縮める)。
    @State private var isShareEntryCollapsed = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// 本文の上の余白。入口を縮めるスクロール量(`MunicipalityShareEntryCollapse.threshold`)にも使う。
    private static let topPadding: CGFloat = 16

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
                    scroll.scrollTo(Self.legendID, anchor: .top)
                }
            }
        }
    }

    private static let legendID = "legend"
    @State private var didOpenLegend = false

    private var page: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if target != nil {
                    MunicipalityHeroView(
                        photos: viewModel.displayedPhotos,
                        silhouette: silhouetteCode.flatMap { silhouetteStore?.municipalityMaps[$0] }
                    )
                    .animation(.spring(duration: 0.35, bounce: 0.3), value: silhouetteCode.flatMap { silhouetteStore?.municipalityMaps[$0] } != nil)
                }

                header

                // 吹き出しが図鑑の操作を遮らないよう、本文の流れの中で案内する。
                if shareSubject != nil {
                    TipView(shareCardTip)
                }

                if let target {
                    YorimichiSpotSection(
                        state: viewModel.spotState,
                        visibleSpots: viewModel.visibleSpots,
                        hiddenSpotCount: viewModel.hiddenSpotCount,
                        photos: viewModel.spotPhotos,
                        areaName: target.areaName,
                        isShowingAll: $viewModel.isShowingAllSpots
                    )
                }

                TriviaCard(style: .highlights, content: municipality?.famousThingsTrivia ?? "")
                TriviaCard(style: .legend, content: municipality?.historyTrivia ?? "")
                    .id(Self.legendID)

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
            .padding(.top, Self.topPadding)
            .padding(.bottom, 32)
        }
        .onScrollGeometryChange(for: Bool.self) { geometry in
            MunicipalityShareEntryCollapse.isCollapsed(
                contentOffsetY: geometry.contentOffset.y, topInset: geometry.contentInsets.top,
                threshold: MunicipalityShareEntryCollapse.threshold(
                    hasHero: target != nil, heroHeight: MunicipalityHeroView.height, topPadding: Self.topPadding
                )
            )
        } action: { _, isCollapsed in
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
                isShareEntryCollapsed = isCollapsed
            }
        }
        .background(Pop.paper.ignoresSafeArea())
        .navigationTitle(displayName)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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
        // 「もっと見る」で増えた行の写真を取る。閉じたときに走っても、取得済みは飛ばすので問い合わせは増えない。
        .task(id: viewModel.isShowingAllSpots) {
            await viewModel.loadVisibleSpotPhotos()
        }
    }

    /// ツールバーの共有ボタン(図鑑のシェアの入口はここ1つ。1.8.0 (6)で見出しごとのボタンは無くした)。
    /// 市区町村のカード(訪れた街は初訪問、まだなら出せる最初の豆知識を選んで開く。種類はシェア画面で切り替えられる)と、
    /// 政令指定都市は区めぐりの地図をシェアできる。両方あるときはメニューで選ぶ。
    ///
    /// 「画像のカードを作る」ことが伝わるよう、共有の矢印ではなくカードの絵に「カードにする」を添え(1.8.0 (7))、
    /// テーマ色のガラスのボタンにして目立たせる。読み進めたら絵だけに縮める。初めて見たときだけ案内を出す。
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
            .buttonStyle(.glassProminent)
            .tint(Pop.theme)
            .onAppear(perform: bounceIfTipShows)
        } else if let initialKind {
            Button {
                presentShare(.municipality(initialKind: initialKind))
            } label: {
                shareCardLabel
            }
            .buttonStyle(.glassProminent)
            .tint(Pop.theme)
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

    /// 案内を出す(まだ押しても閉じてもいない)ときだけ、ボタンを弾ませて目を引く。
    private func bounceIfTipShows() {
        if shareCardTip.shouldDisplay { shareButtonBounce += 1 }
    }

    /// 都道府県のピル、蛍光ペンを引いた市区町村名、訪問の状態。
    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                if let prefectureName = municipality?.prefectureName, !prefectureName.isEmpty {
                    PopPill(text: prefectureName, systemImage: "mappin", fill: Pop.themeSoft)
                }
                // 地図が主役なので、状態は押せない小さなピルで示すだけにする。
                if isVisited {
                    PopPill(text: "訪問済み", systemImage: "checkmark", fill: Pop.yellow)
                } else {
                    // ピルの文字は常に濃い色なので、ダークモードでも明るいままの色で塗る。
                    PopPill(text: "まだ訪れていない", systemImage: "circle.dashed", fill: Pop.onNight)
                }
            }
            MarkerHeading(displayName, size: 32)
            if let historyText {
                Label(historyText, systemImage: "calendar")
                    .font(.subheadline)
                    .foregroundStyle(Pop.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// 初訪問日と訪問回数。Watchの詳細と同じ内容を、iPhoneでも見出しの下に1行で出す。
    /// 政令指定都市そのもの(区の集まり)には1件の記録が無いので出さない。
    private var historyText: String? {
        guard designatedCity == nil, let code = municipality?.code,
              let record = savedPlaces.first(where: { $0.municipality?.code == code }) else { return nil }
        return Self.historyText(firstVisitedAt: record.firstVisitedAt, visitCount: record.visitCount)
    }

    /// 旧版の記録は初訪問日を持たず、回数は確かめられる下限なので「以上」を添える(`SavedPlace`の注記と同じ扱い)。
    static func historyText(firstVisitedAt: Date?, visitCount: Int?) -> String {
        let count = visitCount ?? 1
        guard let firstVisitedAt else { return "訪問 \(count)回以上(初訪問日は以前の記録のため不明)" }
        let date = firstVisitedAt.formatted(.dateTime.year().month().day())
        return "初訪問 \(date)・訪問 \(count)回"
    }
}

/// みどころ・怪奇・都市伝説の読みものカード。図鑑のほか、未訪問の街の誘いシート(`InvitationTriviaPager`)でも使う。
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
    /// シートの中に置くときの小さめの見た目。シート全体が画面に収まるよう、文字と余白を詰める。
    var isCompact = false

    @State private var isExpanded = false

    /// 閉じているときに見せる行数。スポットより下に読みものが続くので、最初は短く見せて全文は開いて読む。
    private static let collapsedLineLimit = 5
    /// これより短い文章は、閉じても数行に収まるので「続きを読む」を出さない。
    /// 実際に行が切れるかを測るほどの精度は要らないため、文字数で決める。
    private static let collapsibleLength = 110

    /// 誘いシートはカードの高さから全体の高さを決めるので、開閉させず全文を見せる。
    private var isCollapsible: Bool {
        !isCompact && content.count > Self.collapsibleLength
    }

    var body: some View {
        VStack(alignment: .leading, spacing: isCompact ? 10 : 14) {
            HStack(spacing: 10) {
                PopIconBadge(systemImage: style.systemImage, fill: style.iconFill, foreground: style.iconForeground, size: isCompact ? 30 : 36)
                MarkerHeading(style.title, size: isCompact ? 18 : 21, marker: style.marker, foreground: style.text)
            }
            // マスタが空欄の場合も「情報なし」へ置き換えず、空欄のまま表示する。元の文章は書き換えず、行数だけを絞る。
            Text(content)
                .font(isCompact ? .subheadline : .body)
                .lineSpacing(isCompact ? 4 : 6)
                .foregroundStyle(style.text)
                .lineLimit(isCollapsible && !isExpanded ? Self.collapsedLineLimit : nil)
                // 横に並べたとき(誘いシート)は、短い方のカードも長い方と同じ高さまで伸ばしてそろえる。
                .frame(maxWidth: .infinity, minHeight: 24, maxHeight: isCompact ? .infinity : nil, alignment: .topLeading)
                .textSelection(.enabled)
            if isCollapsible {
                Button {
                    isExpanded.toggle()
                } label: {
                    Label(isExpanded ? "閉じる" : "続きを読む", systemImage: isExpanded ? "chevron.up" : "chevron.down")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(style.text)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(isCompact ? 14 : 18)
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

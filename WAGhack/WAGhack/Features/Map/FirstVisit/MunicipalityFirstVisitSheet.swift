import SwiftUI

/// 初めての市区町村に出会った時(記録前の誘い)と、実際に記録した直後(記録後の祝福)の
/// どちらでも使う共通シート。`PrefectureFirstVisitSheet`と同じ「儀式感」の演出
/// (要素を1つずつ間を置いて出す)を踏襲しつつ、モードに応じて主役のボタンと文言だけを変える。
/// 節目(25/50/75/100%)は都道府県よりさらに大きな達成として、色をトロフィーの金色にして差別化する。
/// 記録前(invitation)は、みどころ・怪奇・都市伝説のカードを横スワイプで読めるようにして、記録したくなる後押しにする。
/// 記録後(celebration)だけ「みどころを見る」から図鑑(`MunicipalityDetailScreen`)に直接繋げる。
struct MunicipalityFirstVisitSheet: View {
    let mode: MunicipalityFirstVisitMode
    let dismiss: () -> Void
    /// 「みどころを見る」を押した時の遷移。図鑑の1ページとして孤立させず、旅の記録の
    /// ナビゲーション階層(市区町村詳細→都道府県一覧→旅の記録)にそのまま合流させるため、
    /// このシート自身では遷移を持たず、常に呼び出し元(MapScreen)に委ねる。
    let showDetail: () -> Void
    /// 測った高さ。提示側がシートの高さに使う。
    @Binding var height: CGFloat

    @Environment(SilhouetteMapStore.self) private var silhouetteStore: SilhouetteMapStore?
    @State private var showsIcon = false
    @State private var showsTitle = false
    @State private var showsSubtitle = false
    @State private var showsButtons = false
    /// 「この街でできること」の上位の写真。取得は本体の`.task`で非同期に行い、揃うまでは同じ高さの枠を見せる。
    @State private var images = FirstVisitImages()
    @State private var isPresentingShare = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tint: Color { mode.isMilestone ? .yellow : .teal }
    private var icon: String {
        switch mode {
        case .invitation: "mappin.circle.fill"
        case .celebration: mode.isMilestone ? "trophy.fill" : "checkmark.seal.fill"
        }
    }
    private var gradientColors: [Color] { mode.isMilestone ? [.yellow, .orange] : [.teal, .mint] }

    var body: some View {
        FirstVisitSheetLayout(height: $height) {
            VStack(spacing: 20) {
                ZStack {
                    if !reduceMotion {
                        ParticleBurstView(
                            trigger: showsIcon, symbol: "sparkle", color: tint,
                            count: mode.isMilestone ? 14 : 10,
                            distanceRange: mode.isMilestone ? 40...84 : 30...60,
                            sizeRange: mode.isMilestone ? 10...18 : 8...14
                        )
                    }
                    if case .celebration(let result, let municipality?, _) = mode, result.isFirstVisit {
                        VisitStamp(code: municipality.code, store: silhouetteStore, size: 64)
                            .scaleEffect(showsIcon || reduceMotion ? 1 : 1.6)
                            .opacity(showsIcon ? 1 : 0)
                    } else {
                        Image(systemName: icon)
                            .font(.system(size: 52))
                            .foregroundStyle(LinearGradient(colors: gradientColors, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .scaleEffect(showsIcon ? 1 : 0.3)
                            .opacity(showsIcon ? 1 : 0)
                    }
                }
                .frame(height: 70)
                VStack(spacing: 6) {
                    Text(mode.title)
                        .font(.system(.title2, weight: .black))
                        .scaleEffect(showsTitle ? 1 : 0.7)
                        .opacity(showsTitle ? 1 : 0)
                    if case .celebration(let result, _, _) = mode, result.isFirstVisit {
                        Text(result.recordedAt, style: .date)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .opacity(showsSubtitle ? 1 : 0)
                    }
                    Text(mode.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .opacity(showsSubtitle ? 1 : 0)
                }
                if let designatedCity = mode.designatedCity {
                    DesignatedCityFirstVisitCard(city: designatedCity)
                        .opacity(showsSubtitle ? 1 : 0)
                }
                if case .invitation(let municipality, _) = mode {
                    InvitationTriviaPager(municipality: municipality)
                        // 誘いの途中で現在地が別の未訪問の街に変わったら、その街のみどころから見せ直す。
                        .id(municipality.code)
                        .opacity(showsSubtitle ? 1 : 0)
                }
                let imageURLs = images.visibleURLs(for: mode.municipality?.code)
                if !imageURLs.isEmpty {
                    WikipediaImageStrip(urls: imageURLs)
                } else if images.isPending(for: mode.municipality?.code) {
                    WikipediaImageStrip.placeholder
                        .opacity(showsSubtitle ? 1 : 0)
                }
                if let shareSubject = mode.shareSubject {
                    // できあがる初訪問のカードを見せ、そのままシェアできるようにする(1.8.0 (6))。押すとシェア画面で写真などを変えられる。
                    FirstVisitCardPreview(subject: shareSubject) { isPresentingShare = true }
                        .opacity(showsButtons ? 1 : 0)
                }
            }
        } actions: {
            VStack(spacing: 10) {
                primaryButton
                if case .invitation = mode {
                    Button("今は記録しない", action: dismiss)
                        .frame(minHeight: 44)
                        .accessibilityHint("今いる街は地図からもう一度記録できます")
                }
                if mode.showsDetailLink {
                    // 主役は「みどころを見る」(primaryButton)なので、閉じるは控えめな二番手にする。
                    Button(action: dismiss) {
                        Label("閉じる", systemImage: "checkmark")
                            .frame(maxWidth: .infinity)
                    }
                    .popSecondaryButton()
                }
            }
            .opacity(showsButtons ? 1 : 0)
            .offset(y: showsButtons ? 0 : 12)
        }
        .onAppear {
            guard !reduceMotion else {
                showsIcon = true
                showsTitle = true
                showsSubtitle = true
                showsButtons = true
                return
            }
            withAnimation(.spring(response: 0.45, dampingFraction: 0.55)) { showsIcon = true }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7).delay(0.18)) { showsTitle = true }
            withAnimation(.easeOut(duration: 0.3).delay(0.3)) { showsSubtitle = true }
            withAnimation(.spring(response: 0.4, dampingFraction: 0.75).delay(0.4)) { showsButtons = true }
        }
        .sheet(isPresented: $isPresentingShare) {
            if let shareSubject = mode.shareSubject {
                ShareCardSheet(entry: .town(shareSubject, initialKind: .firstVisit))
            }
        }
        .task(id: mode.municipality?.code) {
            guard !Task.isCancelled else { return }
            let request = images.begin(for: mode.municipality?.code)
            guard let municipality = mode.municipality else { return }
            let photos = await WikipediaImageService.shared.townPhotos(
                prefectureName: municipality.prefectureName,
                municipalityName: municipality.municipalityName,
                spotNames: YorimichiSpot.spots(fromJSON: municipality.spotsJSON).map(\.name)
            )
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { images.finish(photos.map(\.imageURL), request: request) }
        }
    }

    @ViewBuilder
    private var primaryButton: some View {
        switch mode {
        case .invitation(let municipality, let save):
            Button(action: save) {
                Label("\(municipality.municipalityName)を記録する", systemImage: "plus.circle.fill")
                    .frame(maxWidth: .infinity)
            }
            .popPrimaryButton()
        case .celebration:
            if mode.showsDetailLink {
                // 記録した直後はその街への関心が最も高いため、図鑑への入口を主役(上・塗りつぶし)にする。
                Button(action: showDetail) {
                    Label("みどころを見る", systemImage: "book.pages")
                        .frame(maxWidth: .infinity)
                }
                .popPrimaryButton()
            } else {
                // 市区町村が特定できず図鑑を開けない場合は、閉じるだけが唯一の操作なので主役に据える。
                Button(action: dismiss) {
                    Label("閉じる", systemImage: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .popPrimaryButton()
            }
        }
    }
}

/// 区の記録で政令指定都市も初めて訪問済みになったことを、祝福シートの中で伝えるカード。
/// 区の豆知識とは別に、市そのものの「みどころ」(例: 名古屋市の名古屋城・ひつまぶし)を見せる。
/// 色は地図の市の外周(`DesignatedCityStyle`)と同じ青にして、地図の線と結びつける。
private struct DesignatedCityFirstVisitCard: View {
    let city: Municipality

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("\(city.municipalityName) はじめて！", systemImage: "building.columns.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Pop.ink)
            if !city.famousThingsTrivia.isEmpty {
                Text(city.famousThingsTrivia)
                    .font(.footnote)
                    .foregroundStyle(Pop.muted)
                    .lineLimit(3)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .popCard(shadow: DesignatedCityStyle.color.opacity(0.3))
        .accessibilityElement(children: .combine)
    }
}

/// 未訪問の街の誘いシートで見せる、みどころと怪奇・都市伝説のカード。最初は必ずみどころを見せ、
/// 横にスワイプ(または上のピルをタップ)すると怪奇・都市伝説に切り替わる。
/// シートの高さは中身から測っているため、高さの決まらないTabViewではなく、長い方のカードに合わせて
/// 高さを取った上に横のページングするScrollViewを重ねる。
private struct InvitationTriviaPager: View {
    private enum Page: CaseIterable {
        case highlights
        case legend

        var style: TriviaCard.Style {
            switch self {
            case .highlights: .highlights
            case .legend: .legend
            }
        }
    }

    let municipality: Municipality

    @State private var page: Page? = .highlights

    private func content(of page: Page) -> String {
        switch page {
        case .highlights: municipality.famousThingsTrivia
        case .legend: municipality.historyTrivia
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            pagePicker
            // 高さを決めるだけの見えないカード。2枚を重ねて、長い方の高さを取る。
            ZStack {
                ForEach(Page.allCases, id: \.self) { page in
                    card(page).hidden()
                }
            }
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
            .overlay {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Page.allCases, id: \.self) { page in
                            card(page)
                                .containerRelativeFrame(.horizontal)
                                .id(page)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $page)
                .scrollIndicators(.hidden)
            }
        }
        .sensoryFeedback(.selection, trigger: page)
    }

    /// 今どちらを見ているかと、もう1枚あることを伝えるピル。タップでもそのページへ切り替えられる。
    private var pagePicker: some View {
        HStack(spacing: 8) {
            ForEach(Page.allCases, id: \.self) { item in
                let isSelected = page == item
                Button {
                    withAnimation(.snappy) { page = item }
                } label: {
                    Label(item.style.title, systemImage: item.style.systemImage)
                        .font(.caption.weight(.heavy))
                        .foregroundStyle(isSelected ? item.style.iconForeground : Pop.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(isSelected ? item.style.iconFill : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(Pop.border, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    private func card(_ page: Page) -> some View {
        TriviaCard(style: page.style, content: content(of: page))
            // ずらした影(4pt)がScrollViewの端で切れないよう、その分だけ内側に収める。
            .padding(.trailing, 4)
            .padding(.bottom, 4)
    }
}

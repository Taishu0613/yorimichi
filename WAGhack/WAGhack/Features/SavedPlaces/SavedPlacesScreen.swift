import SwiftData
import SwiftUI

struct SavedPlacesScreen: View {
    /// 踏破率の集計。持ち主の`MapScreen`が記録の増減に合わせて計算し直したものを受け取る。
    ///
    /// この画面はシートを広げるたびに作り直される。以前はここで全市区町村(約2,000件)を`@Query`で
    /// 読み込んで集計し直しており、それだけでメインスレッドが約0.1秒止まり(シミュレータで計測)、
    /// シートが広がるアニメーションが引っかかって見えていた。同じ集計を2か所で持たないためにも受け取る形にしている。
    let summary: ExplorationSummary

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \SavedPlace.savedAt, order: .reverse) private var savedPlaces: [SavedPlace]
    @State private var store = SavedPlacesStore()
    /// マップのシート内でだけ渡される。プレビューなど渡されない場所では地図を出さない。
    @Environment(SilhouetteMapStore.self) private var silhouetteStore: SilhouetteMapStore?
    @State private var isPresentingShare = false
    @Environment(BadgeStore.self) private var badges: BadgeStore?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query private var prefectures: [VisitedPrefecture]
    @AppStorage("records.order") private var order = RecordOrder.recent
    @State private var region = RecordRegion.all
    @State private var showingBadges = false
    @State private var loadedBadges = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                tab(false)
                tab(true)
            }
            .padding(4)
            .background(Pop.ink.opacity(0.06), in: Capsule())
            .padding(.horizontal, 16)
            .padding(.vertical, 6)

            // 初めて図鑑を開いた後は両方のスクロール位置を保持する。
            ZStack {
                visits.opacity(showingBadges ? 0 : 1)
                    .allowsHitTesting(!showingBadges).accessibilityHidden(showingBadges)
                if loadedBadges {
                    BadgeCollectionView(embedded: true)
                        .opacity(showingBadges ? 1 : 0)
                        .allowsHitTesting(showingBadges).accessibilityHidden(!showingBadges)
                }
            }
        }
        .background(Pop.paper.ignoresSafeArea())
        .task { await silhouetteStore?.loadJapanMapIfNeeded() }
        .navigationTitle("旅の記録")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !showingBadges {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("地図をシェア", systemImage: "square.and.arrow.up") { isPresentingShare = true }
                }
            }
        }
        .sheet(isPresented: $isPresentingShare) {
            // 旅の記録は日本全体の記録なので全国のカードから始める。都道府県・政令指定都市にはシェア画面で切り替えられる。
            ShareCardSheet(entry: .region(.japan), silhouetteStore: silhouetteStore)
        }
        .confirmVisitDeletion(store: store, context: modelContext)
        .alert("削除できませんでした", isPresented: Binding(
            get: { store.deletionErrorMessage != nil },
            set: { if !$0 { store.deletionErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.deletionErrorMessage ?? "不明なエラーが発生しました。")
        }
    }

    private func tab(_ collection: Bool) -> some View {
        let selected = showingBadges == collection
        let count = badges?.statuses.filter(\.isEarned).count ?? 0
        let unread = collection && badges?.hasNew == true
        return Button {
            if collection { loadedBadges = true }
            showingBadges = collection
        } label: {
            HStack(spacing: 5) {
                Text(collection ? "バッジ図鑑" : "訪問記録")
                if collection && !typeSize.isAccessibilitySize {
                    Text("\(count)").font(.caption.bold()).padding(.horizontal, 7)
                        .background(Pop.yellow, in: Capsule())
                }
                if unread { Circle().fill(.red).frame(width: 8, height: 8) }
            }
            .font(.subheadline.bold())
            .foregroundStyle(Pop.ink)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(selected ? Pop.paper : Color.clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(collection ? "BadgeTab" : "VisitTab")
        .accessibilityLabel(collection ? "バッジ図鑑、獲得\(count)個" + (unread ? "、新着あり" : "") : "訪問記録")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var visits: some View {
        let excludedPlaces = store.excludedPlaces(savedPlaces, summary: summary)
        let areas = summary.visitedPrefectures.filter { region == .all || RecordRegion.region($0.code) == region }
        let dates = order == .recent ? RecordOrder.dates(places: savedPlaces, prefectures: prefectures) : [:]
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12, pinnedViews: [.sectionHeaders]) {
                RecordSummary(summary: summary, japan: silhouetteStore?.japanMap)
                if !savedPlaces.isEmpty {
                    PopSectionHeader(title: "最近の記録", marker: Pop.themeSoft)
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeSize.isAccessibilitySize ? 1 : 3)) {
                        ForEach(savedPlaces.prefix(3)) { place in
                            NavigationLink {
                                MunicipalityDetailScreen(municipality: place.municipality, fallbackName: place.address)
                            } label: {
                                VStack(spacing: 4) {
                                    if let municipality = place.municipality {
                                        VisitStamp(code: municipality.code, store: silhouetteStore, size: 42)
                                    }
                                    Text(place.displayName).font(.subheadline.bold()).lineLimit(2).minimumScaleFactor(0.8)
                                    Text(place.savedAt, format: .dateTime.month().day()).font(.caption).foregroundStyle(Pop.muted)
                                }
                                .frame(maxWidth: .infinity, minHeight: 94)
                                .padding(.vertical, 5)
                                .popCard(shadow: Pop.themeSoft)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if summary.visitedPrefectures.isEmpty {
                    PopFootnote("地図で今いる街の名前を確認して、最初の街を記録しましょう。")
                    PopFootnote("地図で街を長押しして、浮かんだ形を上にはらうと、街の図鑑が開きます。")
                } else {
                    Section {
                        if areas.isEmpty {
                            Button("この地方の記録はありません。全地方を表示") { region = .all }
                        }
                        ForEach(order.sorted(areas, lastVisit: dates)) { area in
                            NavigationLink {
                                PrefectureExplorationScreen(prefectureCode: area.code, name: area.name)
                            } label: {
                                RecordPrefectureRow(area: area)
                                    // DividerはVStackに入れないと、行の中央を通る縦線になる。
                                    .overlay(alignment: .bottom) { VStack { Divider() } }
                            }
                            .buttonStyle(.plain)
                        }
                    } header: {
                        VStack(alignment: .leading, spacing: 0) {
                            PopSectionHeader(title: "記録した都道府県")
                            HStack {
                                Menu {
                                    Picker("地方", selection: $region) {
                                        ForEach(RecordRegion.allCases) { Text($0.rawValue).tag($0) }
                                    }
                                } label: { Label(region.rawValue, systemImage: "line.3.horizontal.decrease.circle") }
                                Spacer()
                                Menu {
                                    Picker("並び順", selection: $order) {
                                        ForEach(RecordOrder.allCases) { Text($0.rawValue).tag($0) }
                                    }
                                } label: { Label(order.rawValue, systemImage: "arrow.up.arrow.down") }
                            }
                            .font(.subheadline.bold()).frame(minHeight: 44)
                        }
                        .padding(.top, 6).background(Pop.paper)
                    }
                }
                if !excludedPlaces.isEmpty {
                    PopSectionHeader(title: "踏破率に含まれない記録", marker: Pop.themeSoft)
                    ForEach(excludedPlaces) { place in
                        PopNavigationCard {
                            MunicipalityDetailScreen(municipality: place.municipality, fallbackName: place.address)
                        } label: {
                            Text(place.displayName)
                                .font(.headline)
                                .foregroundStyle(Pop.ink)
                        }
                        // カードはListのスワイプ削除が使えないため、長押しのメニューから削除する。
                        .contextMenu {
                            Button("記録を削除", systemImage: "trash", role: .destructive) {
                                store.requestDeletion([place])
                            }
                        }
                    }
                    PopFootnote("区を特定できない市の記録や、市区町村が未確定の記録です。長押しで削除できます。")
                }

                // 通知・有料機能・地図の出典は、フッターの歯車から開く設定画面(SettingsScreen)に置く。
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
    }
}
#Preview {
    NavigationStack {
        SavedPlacesScreen(summary: ExplorationSummary(prefectures: [], eligibleCodes: []))
    }
    .modelContainer(for: [SavedPlace.self, Municipality.self, VisitedPrefecture.self], inMemory: true)
}

import SwiftData
import SwiftUI

struct PrefectureExplorationScreen: View {
    /// 開いたときに見せる分類(1.8.0 (31))。地図で浮かせた23区まるごとを上へ払うと、東京都のページをこの分類の所で開く。
    enum ListGroup: Hashable {
        /// 東京23区の分類。
        case tokyoSpecialWards
    }

    let prefectureCode: String
    let name: String
    /// 開いたときにその分類までスクロールし、少しの間だけ縁を光らせる。nilなら一番上から見せる。
    var highlightedGroup: ListGroup?

    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Municipality.code) private var municipalities: [Municipality]
    @Query private var savedPlaces: [SavedPlace]
    @Query private var visitedPrefectures: [VisitedPrefecture]
    @State private var store = SavedPlacesStore()
    /// マップのシート内でだけ渡される。プレビューなど渡されない場所では地図を出さない。
    @Environment(SilhouetteMapStore.self) private var silhouetteStore: SilhouetteMapStore?
    @State private var isPresentingShare = false
    /// `highlightedGroup`の縁を光らせているか。開いた直後に一度だけtrueにして消す。
    @State private var isHighlighting = false

    var body: some View {
        let summary = store.summary(municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures)
        let prefecture = summary.prefectures.first { $0.code == prefectureCode }

        // 旅の記録・市区町村詳細と同じPOPなカードを並べるため、ListではなくScrollViewにする。
        ScrollViewReader { scrollProxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 16) {
                    if let prefecture {
                        HStack(alignment: .top, spacing: 12) {
                            ExplorationProgressCard(title: "\(name)の市区町村制覇率", progress: prefecture.progress)
                            // 読み込み前も枠は確保し、地図が現れたときに文字の折り返しが変わって揺れないようにする。
                            Group {
                                if let prefectureMap = silhouetteStore?.prefectureMaps[prefectureCode] {
                                    // 塗りを隣の踏破率と一致させるため、踏破率と同じ訪問済みコードを使う。
                                    SilhouetteMapView(map: prefectureMap, visitedCodes: prefecture.visitedCodes)
                                        .transition(.opacity)
                                }
                            }
                            .frame(width: SilhouetteMapStore.progressMapSize, height: SilhouetteMapStore.progressMapSize)
                            .padding(.top, 8)
                            .animation(.easeOut(duration: 0.25), value: silhouetteStore?.prefectureMaps[prefectureCode] != nil)
                        }
                        .padding(16)
                        .popCard(shadow: Pop.yellow.opacity(0.7))

                        let cities = prefecture.designatedCities.filter(\.isVisited)
                        if !cities.isEmpty {
                            PopSectionHeader(title: "政令指定都市", marker: Pop.themeSoft)
                            ForEach(cities) { city in
                                PopNavigationCard {
                                    MunicipalityDetailScreen(
                                        municipality: municipalities.first { $0.code == city.code },
                                        fallbackName: city.name,
                                        designatedCity: city
                                    )
                                } label: {
                                    DesignatedCityExplorationRow(city: city)
                                }
                            }
                            PopFootnote("区を1つ訪れると市も訪問済みになり、地図で市の外周が水色の線で囲まれます。")
                        }

                        // 東京都は23区を1つの分類にまとめ、多摩・島しょの市町村と分ける(1.8.0 (31))。
                        // 23区そのものの詳細(みどころ・都市伝説)は持たないので、見出しの進み具合だけで行き先は無い。
                        if let wards = prefecture.tokyoSpecialWards {
                            PopSectionHeader(title: TokyoSpecialWards.name, marker: TokyoSpecialWardsStyle.listColor.opacity(0.35))
                            VStack(alignment: .leading, spacing: 16) {
                                TokyoSpecialWardsProgressRow(wards: wards)
                                    .padding(14)
                                    .popCard(shadow: TokyoSpecialWardsStyle.listColor.opacity(0.35))
                                let visitedWards = prefecture.visitedMunicipalities.filter { TokyoSpecialWards.contains(code: $0.code) }
                                if visitedWards.isEmpty {
                                    Text("23区の区を訪れると、ここに集まります")
                                        .font(.subheadline)
                                        .foregroundStyle(Pop.muted)
                                }
                                ForEach(visitedWards) { entry in
                                    municipalityCard(entry)
                                }
                            }
                            .padding(8)
                            .background {
                                // 地図から23区を開いたときだけ、分類の範囲を紫の縁で少しの間だけ示す。
                                RoundedRectangle(cornerRadius: Pop.cornerRadius + 6, style: .continuous)
                                    .stroke(TokyoSpecialWardsStyle.listColor, lineWidth: 3)
                                    .opacity(isHighlighting ? 1 : 0)
                            }
                            .padding(-8)
                            .id(ListGroup.tokyoSpecialWards)

                            PopSectionHeader(title: "多摩・島しょ")
                        } else {
                            PopSectionHeader(title: "訪れた市区町村")
                        }
                        let entries = prefecture.visitedMunicipalitiesOutsideTokyoSpecialWards
                        if entries.isEmpty {
                            Text("マップの「この場所を記録する」から旅をはじめよう")
                                .font(.subheadline)
                                .foregroundStyle(Pop.muted)
                        }
                        ForEach(entries) { entry in
                            municipalityCard(entry)
                        }
                        PopFootnote("訪れた市区町村がここに集まります。みどころは訪問後に確認できます。長押しで訪問を削除できます。")
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .task(id: highlightedGroup) {
                await scrollToHighlightedGroup(using: scrollProxy)
            }
        }
        // ナビゲーションバーの裏と下端まで白く塗り、シートのガラスが透けて灰色っぽく見えないようにする。
        .background(Pop.paper.ignoresSafeArea())
        .task { await silhouetteStore?.loadPrefectureMapIfNeeded(code: prefectureCode) }
        .navigationTitle(name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("\(name)の地図をシェア", systemImage: "square.and.arrow.up") { isPresentingShare = true }
            }
        }
        .sheet(isPresented: $isPresentingShare) {
            ShareCardSheet(entry: .region(.prefecture(code: prefectureCode)), silhouetteStore: silhouetteStore)
        }
        .alert("削除できませんでした", isPresented: Binding(
            get: { store.deletionErrorMessage != nil },
            set: { if !$0 { store.deletionErrorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.deletionErrorMessage ?? "不明なエラーが発生しました。")
        }
    }
}

extension PrefectureExplorationScreen {
    /// 訪れた市区町村の1枚。押すと市区町村の詳細へ進み、長押しのメニューから訪問を削除できる。
    @ViewBuilder
    private func municipalityCard(_ entry: ExplorationMunicipality) -> some View {
        if let municipality = municipalities.first(where: { $0.code == entry.code }) {
            PopNavigationCard {
                MunicipalityDetailScreen(municipality: municipality, fallbackName: entry.name)
            } label: {
                MunicipalityExplorationRow(name: entry.name, trivia: municipality.famousThingsTrivia)
            }
            // カードはListのスワイプ削除が使えないため、長押しのメニューから削除する。
            .contextMenu {
                Button("訪問を削除", systemImage: "trash", role: .destructive) {
                    let visits = savedPlaces.filter { $0.municipality?.code == entry.code }
                    store.delete(visits, from: modelContext)
                }
            }
        }
    }

    /// 開いたときに`highlightedGroup`の分類までスクロールし、縁を少しの間だけ光らせる。
    /// シートの押し上げ(ナビゲーションの遷移)と重なるとスクロールが効かないことがあるので、一呼吸置いてから動かす。
    private func scrollToHighlightedGroup(using scrollProxy: ScrollViewProxy) async {
        guard let highlightedGroup else { return }
        try? await Task.sleep(for: .milliseconds(350))
        guard !Task.isCancelled else { return }
        withAnimation(.easeInOut(duration: 0.3)) {
            scrollProxy.scrollTo(highlightedGroup, anchor: .top)
        }
        withAnimation(.easeOut(duration: 0.25)) { isHighlighting = true }
        try? await Task.sleep(for: .seconds(1.6))
        withAnimation(.easeIn(duration: 0.4)) { isHighlighting = false }
    }
}

/// 東京23区の分類の見出しに置く進み具合(1.8.0 (31))。政令指定都市の行(`DesignatedCityExplorationRow`)と同じ形で、
/// 色は地図の23区の紫にそろえる。23区そのものの詳細は持たないので、押しても進まない。
private struct TokyoSpecialWardsProgressRow: View {
    let wards: DesignatedCityExploration

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: wards.isComplete ? "crown.fill" : "square.grid.3x3.fill")
                .foregroundStyle(TokyoSpecialWardsStyle.listColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("23区めぐり").font(.headline.weight(.heavy))
                    Spacer()
                    Text("\(wards.progress.visited) / \(wards.progress.total) 区")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                }
                .foregroundStyle(Pop.ink)
                PopProgressBar(fraction: wards.progress.fraction, fill: TokyoSpecialWardsStyle.listColor)
                    .accessibilityLabel("23区の踏破率")
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// 政令指定都市の1行。色は地図の市の外周(`DesignatedCityStyle`)と同じ青にそろえる。
private struct DesignatedCityExplorationRow: View {
    let city: DesignatedCityExploration

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: city.isComplete ? "crown.fill" : "building.columns.fill")
                .foregroundStyle(DesignatedCityStyle.color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(city.name).font(.headline.weight(.heavy))
                    Spacer()
                    Text("\(city.progress.visited) / \(city.progress.total) 区")
                        .font(.subheadline.weight(.bold))
                        .monospacedDigit()
                }
                .foregroundStyle(Pop.ink)
                PopProgressBar(fraction: city.progress.fraction, fill: DesignatedCityStyle.color)
                    .accessibilityLabel("区の踏破率")
            }
        }
    }
}

private struct MunicipalityExplorationRow: View {
    let name: String
    let trivia: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .foregroundStyle(.teal)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Pop.ink)
                Text(trivia.isEmpty ? "訪問済み" : trivia)
                    .font(.caption)
                    .foregroundStyle(Pop.muted)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
    }
}

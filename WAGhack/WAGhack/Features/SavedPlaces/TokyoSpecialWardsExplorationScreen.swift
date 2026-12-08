import SwiftData
import SwiftUI

/// 東京23区の制覇率のページ(1.8.0 (32)、ユーザーの指定)。東京都のページの「東京23区」の行と、地図で23区まるごとを上へ払ったときに開く。
///
/// 23区の制覇率(○/23区と割合、紫のバー)と、23区の区を訪れた区・まだの区に分けて並べる。
/// 23区そのもののみどころ・都市伝説は持たない(23区は市ではないため)。区を押すと区の詳細へ進む(県 → 東京23区 → 区)。
struct TokyoSpecialWardsExplorationScreen: View {
    @Environment(\.modelContext) private var modelContext
    /// 東京都の行の、集計に使う列と行に出すみどころだけ読む(`Municipality.summaryDescriptor(prefectureCode:adding:)`)。
    /// 画面へ進む瞬間や、地図から区の詳細を開いて裏に積まれる瞬間に固まらないように。
    @Query(Municipality.summaryDescriptor(
        prefectureCode: TokyoSpecialWards.prefectureCode, adding: [\.famousThingsTrivia]
    )) private var municipalities: [Municipality]
    @Query private var savedPlaces: [SavedPlace]
    @Query private var visitedPrefectures: [VisitedPrefecture]
    @State private var store = SavedPlacesStore()

    var body: some View {
        let summary = store.summary(municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures)
        let wards = summary.tokyoSpecialWards

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let wards {
                    ExplorationProgressCard(
                        title: "\(TokyoSpecialWards.name)の制覇率", progress: wards.progress, unit: "区",
                        barFill: TokyoSpecialWardsStyle.listColor
                    )
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .popCard(shadow: TokyoSpecialWardsStyle.listColor.opacity(0.35))

                    let visitedWards = wards.wards.filter { wards.visitedWardCodes.contains($0.code) }
                    let unvisitedWards = wards.wards.filter { !wards.visitedWardCodes.contains($0.code) }

                    PopSectionHeader(title: "訪れた区", marker: TokyoSpecialWardsStyle.listColor.opacity(0.35))
                    if visitedWards.isEmpty {
                        Text("マップの「この場所を記録する」から23区めぐりをはじめよう")
                            .font(.subheadline)
                            .foregroundStyle(Pop.muted)
                    }
                    ForEach(visitedWards) { ward in
                        visitedWardCard(ward)
                    }

                    if !unvisitedWards.isEmpty {
                        PopSectionHeader(title: "まだ訪れていない区")
                        ForEach(unvisitedWards) { ward in
                            unvisitedWardCard(ward)
                        }
                    }
                    PopFootnote("区を押すと、その区のみどころを確認できます。訪れた区は長押しで訪問を削除できます。")
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
        }
        // 都道府県のページと同じく、シートのガラスが透けて灰色っぽく見えないよう白く塗る。
        .background(Pop.paper.ignoresSafeArea())
        .navigationTitle(TokyoSpecialWards.name)
        .navigationBarTitleDisplayMode(.inline)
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

extension TokyoSpecialWardsExplorationScreen {
    /// 訪れた区の1枚。都道府県のページの市区町村の1枚(`PrefectureExplorationScreen.municipalityCard`)と同じ見た目と操作。
    @ViewBuilder
    private func visitedWardCard(_ ward: ExplorationMunicipality) -> some View {
        if let municipality = municipalities.first(where: { $0.code == ward.code }) {
            PopNavigationCard {
                MunicipalityDetailScreen(municipality: municipality, fallbackName: ward.name)
            } label: {
                MunicipalityExplorationRow(name: ward.name, trivia: municipality.famousThingsTrivia)
            }
            .contextMenu {
                Button("訪問を削除", systemImage: "trash", role: .destructive) {
                    let visits = savedPlaces.filter { $0.municipality?.code == ward.code }
                    store.delete(visits, from: modelContext)
                }
            }
        }
    }

    /// まだ訪れていない区の1枚。押せば区の詳細へ進める(地図で区を浮かせて上へ払ったときと同じ画面)。
    private func unvisitedWardCard(_ ward: ExplorationMunicipality) -> some View {
        PopNavigationCard {
            MunicipalityDetailScreen(municipality: municipalities.first { $0.code == ward.code }, fallbackName: ward.name)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "circle.dashed")
                    .foregroundStyle(Pop.muted)
                    .accessibilityHidden(true)
                Text(ward.name)
                    .font(.headline.weight(.heavy))
                    .foregroundStyle(Pop.ink)
                Spacer()
                Text("まだ")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Pop.muted)
            }
        }
    }
}

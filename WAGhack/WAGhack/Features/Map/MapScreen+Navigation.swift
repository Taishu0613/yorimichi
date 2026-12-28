import MapKit
import SwiftData
import SwiftUI

extension MapScreen {
    /// ピン、または現在地バッジから詳細を開いているか。どちらも「都道府県 → 詳細」までpathを積んで中段で見せる。
    /// バッジの詳細は地図と並べて見るものではないので含めない(旅の記録と同じ全画面の1段で見せる)。
    var isShowingDetailRoute: Bool {
        selectedPlace != nil || sheets.sheetPath.contains { !$0.isBadge }
    }

    /// 詳細表示中だけ中段を持つ。旅の記録だけを開いたときは全画面の1段にする。
    private var sheetDetents: Set<PresentationDetent> {
        isShowingDetailRoute ? [.medium, .large] : [.large]
    }

    /// 詳細を中段で見ている間は、シートの上に見えている地図も触れるようにする。
    private var backgroundInteraction: PresentationBackgroundInteraction {
        isShowingDetailRoute ? .enabled(upThrough: .medium) : .disabled
    }

    func handleSelectionChange() {
        if let selectedPlace {
            pressedAreaNameHideTask?.cancel()
            pressedAreaName = nil
            // ピンを選ぶと地図がそのピンへ動いて再記録の場所から離れるため、吹き出しは待たずに消す。
            ceremony.rerecordConfirmation = nil
            // ピンの地点だけでなく、その区域(都道府県の表示なら都道府県)全体が収まる縮尺で見せる。
            if let municipality = selectedPlace.municipality {
                requestAreaFocus(on: municipality, at: selectedPlace.coordinate)
            } else {
                camera.focusTask?.cancel()
                focusMap(on: selectedPlace.coordinate)
            }
            // 展開済みかどうかに関わらず、ここでpathを確定させる(展開側では計算し直さない)。
            sheets.sheetPath = MapSheetRoute.expandedRoutes(for: selectedPlace)
            presentSheet(at: .medium)
        } else if sheets.isSheetExpanded, sheets.sheetPath.contains(where: \.isPlaceDetail) {
            // ピン以外の場所をタップして選択が外れたら、シートを閉じてフッターへ戻す。
            // 長押しした区域・現在地バッジの詳細を開くときも選択を外すが、そのときはpathが先にその詳細へ
            // 置き換わっているので閉じない(閉じると開いたばかりのシートが消える)。
            sheets.isSheetExpanded = false
        }
    }

    /// ロック画面の表示後に記録が消えていたら画面を変えない。設定とは同時に提示しない。
    @discardableResult
    func openTravelDetailIfReady() -> Bool {
        // 誘いのシートが先に出ていても、閉じた後に詳細を重ねて開かないよう、ここで行き先を手放す。
        if travelArrival == .invite {
            sheets.pendingTravel = nil
            return false
        }
        guard canOpenTravelDetail, let destination = sheets.pendingTravel else { return false }
        guard let municipality = municipalities.first(where: { $0.code == destination.code }) else {
            sheets.pendingTravel = nil
            return false
        }
        if sheets.isSettingsPresented {
            sheets.isSettingsPresented = false
            return true
        }
        sheets.pendingTravel = nil
        showMunicipalityDetail(municipality, detent: .large, showsLegend: destination.showsLegend)
        return true
    }

    /// Siriやショートカットの「地図を開く」と、旅行モードのリンク。記録や設定を閉じ、見ていた範囲のまま地図を出す。
    func showMap() {
        sheets.cancelPending()
        sheets.pendingTravel = nil
        sheets.isTripGuidePending = false
        sheets.isSettingsPresented = false
        sheets.isSheetExpanded = false
    }

    func openTripTown(_ code: String, detent: PresentationDetent = .medium, showsLegend: Bool = false) {
        guard let town = municipalities.first(where: { $0.code == code }) else { return }
        showMunicipalityDetail(town, detent: detent, showsLegend: showsLegend)
        requestCurrentAreaFocus(town)
    }

    /// ヘッダー下の現在地バッジをタップしたら、選択中のピンを解除して現在地自身の詳細を見せる。
    func handleCurrentLocationBadgeTap() {
        guard let municipality = viewModel.currentVisit?.municipality else { return }
        showMunicipalityDetail(municipality, detent: .medium)
        requestCurrentAreaFocus(municipality)
    }

    /// ヘッダーの市区町村ページをタップしたら、表示中の都道府県の市区町村踏破率を開く。
    /// 旅の記録(都道府県一覧)の階層に積むので、シート内の戻る操作でそのまま旅の記録まで遡れる。
    ///
    /// `showMunicipalityDetail`と違い、ピンの選択は解除しない。ヘッダーの都道府県は選択中のピンに
    /// 追従しているため、解除するとヘッダーだけ現在地の都道府県に戻って開いた一覧と食い違ううえ、
    /// 選択解除を受けた`handleSelectionChange`が展開中のシートを折りたたんでしまうため。
    /// 選択はシートを折りたたんだ時に`handleExpansionChange`で解除される。
    func showPrefectureProgress(_ prefecture: PrefectureExploration) {
        sheets.sheetPath = [.prefecture(code: prefecture.code, name: prefecture.name)]
        presentSheet(at: .large)
    }

    /// ヘッダーの全国ページをタップしたら、旅の記録(都道府県の踏破率)そのものを開く。
    /// ピンの選択を解除しない理由は`showPrefectureProgress`と同じ。
    func showNationwideProgress() {
        sheets.sheetPath = []
        presentSheet(at: .large)
    }

    /// 市区町村詳細を、都道府県一覧(旅の記録)のナビゲーション階層に乗せて開く。現在地バッジ・
    /// 記録儀式シートの「みどころを見る」など、どこから開いても同じ階層(詳細→都道府県一覧→
    /// 旅の記録)に合流させ、その階層をそのまま遡って戻れるようにする(孤立した画面にしない)。
    private func showMunicipalityDetail(_ municipality: Municipality, detent: PresentationDetent, showsLegend: Bool = false) {
        selectedPlaceID = nil
        sheets.sheetPath = MapSheetRoute.municipalityDetailRoutes(municipality, showsLegend: showsLegend)
        presentSheet(at: detent)
    }

    /// 儀式・誘いのシートの「みどころを見る」。そのシートを閉じるアニメーションの最中に旅の記録のシートを
    /// 出すと提示が重なって無視されるため、一呼吸置いてから開く。pathは先に積む。お祝いシートの
    /// onDismissが「みどころへ進んだか」をpathで判定するため、閉じる前に確定させておく必要がある。
    func showMunicipalityDetailAfterCeremony(_ municipality: Municipality) {
        selectedPlaceID = nil
        sheets.sheetPath = MapSheetRoute.municipalityDetailRoutes(municipality)
        sheets.presentAfterDismissal()
    }

    /// 旅の記録のシートを指定の高さで開く。既に開いていれば高さだけ変える。
    /// pathは呼び出し側が先に確定させること(高さの候補`sheetDetents`がpathで決まるため)。
    func presentSheet(at detent: PresentationDetent) {
        sheets.present(at: detent)
    }

    /// pathは常に呼び出し側(ピン選択・現在地バッジ・旅の記録リンク)が展開前に確定させるので、
    /// ここでは折りたたんだ時の後片付けだけ行う。
    func handleExpansionChange(_ isExpanded: Bool) {
        guard !isExpanded else {
            // 広げると再記録ボタンが隠れ、「更新済み」の続きを見届けられないため、吹き出しごと待たずに消す。
            ceremony.rerecordConfirmation = nil
            return
        }
        // 画面が広がって地図の横の欄へ移したとき(`MapSheetState.setUsesSidePanel`)は、見ていた階層とピンの選択を残す。
        // 見送っていた儀式・誘いの回収だけ行う。
        if !sheets.usesSidePanel {
            sheets.reset()
            selectedPlaceID = nil
        }
        // ピン選択中・旅の記録展開中(「みどころを見る」からの遷移含む)は儀式シートの表示を
        // 保留するため、フッターに戻った時に再判定する。本人が見送った街では再表示しない。
        handlePrefectureVisitChange()
        handleMunicipalityVisitChange()
    }

    /// 下へスワイプして閉じると`sheets.isSheetExpanded`がfalseになり、`handleExpansionChange`で後片付けする。
    func sheetContent() -> some View {
        expandedSheetContent
            .presentationDetents(sheetDetents, selection: $sheets.sheetDetent)
            // iOS 26のシートは途中の高さだとガラスになり、白いカードの後ろが透けて灰色っぽく見えるため、白で塗る。
            .presentationBackground(Pop.paper)
            .presentationBackgroundInteraction(backgroundInteraction)
            .presentationDragIndicator(.visible)
    }

    /// 横に広い画面で地図の左に並べる旅の記録。中身と階層はシートと同じ(`MapRecordsNavigation`)なので、
    /// ピン・長押し・ヘッダーなど、シートを開いていた操作はそのままこの欄の表示を切り替える。
    var recordsSidePanel: some View {
        expandedSheetContent
            .background(Pop.paper.ignoresSafeArea())
            .overlay(alignment: .trailing) {
                Divider().ignoresSafeArea()
            }
    }

    private var expandedSheetContent: some View {
        MapRecordsNavigation(path: $sheets.sheetPath, summary: summary, municipalities: municipalities)
            .environment(silhouetteStore)
            .environment(badgeStore)
            .environment(\.showBadgeAreaOnMap, showBadgeArea)
            .environment(\.badgeCurrentPrefectureCode, viewModel.currentVisit?.municipality.prefectureCode)
    }
}

/// 地図本体のonChangeを増やすと型検査が重くなるため、合図の受け取りだけを分ける。
struct MapOpenRequest: ViewModifier {
    @Environment(MapOpener.self) private var opener: MapOpener?
    let open: () -> Void

    func body(content: Content) -> some View {
        content.onChange(of: opener?.requests) { _, _ in open() }
    }
}

/// 戻る操作は親の経路を更新する。集計とマスタは地図と同じスナップショットを読む。
private struct MapRecordsNavigation: View {
    @Binding var path: [MapSheetRoute]
    let summary: ExplorationSummary
    let municipalities: [Municipality]

    var body: some View {
        NavigationStack(path: $path) {
            SavedPlacesScreen(summary: summary)
                .navigationDestination(for: MapSheetRoute.self) { route in
                    switch route {
                    case .prefecture(let code, let name):
                        PrefectureExplorationScreen(prefectureCode: code, name: name)
                    case .tokyoSpecialWards:
                        TokyoSpecialWardsExplorationScreen()
                    case .municipalityDetail(let place):
                        MunicipalityDetailScreen(municipality: place.municipality, fallbackName: place.address)
                    case .currentMunicipalityDetail(let municipality, let showsLegend):
                        MunicipalityDetailScreen(
                            municipality: municipality, fallbackName: municipality.municipalityName, opensLegend: showsLegend
                        )
                    case .designatedCityDetail(let code):
                        if let city = summary.prefectures.lazy.flatMap(\.designatedCities).first(where: { $0.code == code }) {
                            MunicipalityDetailScreen(
                                municipality: municipalities.first { $0.code == code },
                                fallbackName: city.name,
                                designatedCity: city
                            )
                        }
                    case .badgeCollection:
                        BadgeCollectionView()
                    case .badge(let id):
                        BadgeDetailView(badgeID: id)
                    }
                }
        }
    }
}

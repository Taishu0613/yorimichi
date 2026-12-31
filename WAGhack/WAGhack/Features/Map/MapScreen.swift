import MapKit
import SwiftData
import SwiftUI

struct MapScreen: View {
    /// マスタ準備中・チュートリアル表示中はfalse。ContentViewは初期化の重さを先に済ませるため、
    /// それらの裏でもMapScreenを生成しておく。falseの間はシートの提示も現在地取得(位置情報の
    /// 許可ダイアログ)も始めない。出してしまうと手前の読み込み画面やチュートリアルをシートが覆う。
    let isActive: Bool
    /// 同期前のマスタから集計した結果をキャッシュしない。
    let isMasterReady: Bool
    /// 市区町村の初訪問のお祝いシートを閉じたとき(みどころへ進んだときを除く)に呼ぶ。
    let onFirstVisitCelebrationFinished: () -> Void
    @State private(set) var reviewRequestGate = ReviewRequestGate()
    /// 少し慣れた頃にふわっと出す操作の案内(長押し・上へのスワイプ)。
    @State private(set) var laterTipGate = LaterTipGate()

    // 分割先のextensionとは同じ状態を共有する。呼び出し側が渡すのは画面の入力だけ。
    init(
        isActive: Bool = true,
        isMasterReady: Bool = true,
        onFirstVisitCelebrationFinished: @escaping () -> Void = {}
    ) {
        self.isActive = isActive
        self.isMasterReady = isMasterReady
        self.onFirstVisitCelebrationFinished = onFirstVisitCelebrationFinished
    }

    @Environment(TravelModeStore.self) var mapTravel: TravelModeStore?
    @Environment(\.modelContext) var modelContext
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// 旅の記録を地図の横に並べる広さのときの欄の幅と折り目の幅。並べられない広さならnil(`MapSidePanelLayout`)。
    @State private var sidePanel: MapSidePanelLayout.Geometry?
    @Query(sort: \SavedPlace.savedAt, order: .reverse) var savedPlaces: [SavedPlace]
    @Query(Municipality.summaryDescriptor()) var municipalities: [Municipality]
    @Query var visitedPrefectures: [VisitedPrefecture]

    @State private(set) var camera = MapViewportState()
    @State private(set) var viewModel = MapViewModel()
    /// 市区町村ポリゴン(パズルのピース)の形。訪問済みかどうかは進捗の更新時に計算する。
    @State private(set) var puzzleStore = MunicipalityPuzzleStore()
    /// 踏破率ヘッダーやシート内の進捗に添える小さな地図。シート内の画面へはenvironmentで渡す。
    @State private(set) var silhouetteStore = SilhouetteMapStore()
    /// 地図の区域に重ねる演出(記録したときの「はまる」演出・未訪問の区域の脈打ち)と、その触覚。
    @State private(set) var areaEffect = MapAreaEffectController()
    /// 記録した場所のピンを地図に出すか。塗り分けを見たいときに隠せるようにする。
    /// 次回起動時も同じ表示で始められるよう端末に保存する(表示の好みなのでSwiftDataには持たない)。
    @AppStorage("map.showsPlacePins") var showsPlacePins = true
    /// ユーザーが選んだ踏破率ヘッダーのページ。地図の塗り分けも連動させるため、ヘッダーではなくここで持つ。
    /// 次回起動時も同じ表示で始められるよう端末に保存する。初期値は従来どおり全国(都道府県)ページ。
    /// 実際に表示するページは`progressPage`を参照すること。
    @AppStorage("map.progressPage") var preferredProgressPage: MapProgressPage = .prefectures
    @State var selectedPlaceID: PersistentIdentifier?
    /// 地図を長押しした区域の名前。指を離した後、吹き出しで少しの間だけ出す(`handleMapLongPress`)。
    /// 押している間の吹き出しは、浮かせた区域と一緒に`MapLiftedAreaOverlay`が描く。
    @State var pressedAreaName: PressedAreaName?
    /// 長押しで浮かせている区域と、浮かせてからの指の移動量。上へスワイプするとその区域の詳細を開く(`handleMapLongPress`)。
    @State private(set) var areaLift = MapAreaLiftController()
    /// 政令指定都市まるごとを浮かせたあと、押し続けたら指の下の区に切り替える待ち(`narrowToWardAfterHolding`)。
    @State var areaNarrowingTask: Task<Void, Never>?
    /// 区域名の吹き出しを消すまでの待ち。続けてタップしたら取り消して、最後のタップから数え直す。
    @State var pressedAreaNameHideTask: Task<Void, Never>?
    @State var actionTask: Task<Void, Never>?
    @State private(set) var sheets = MapSheetState()
    @State private(set) var ceremony = MapVisitPresentation()
    /// 都道府県・市区町村どちらの初訪問儀式よりも先に実行したい処理を一時的に預かる。
    /// 日本の儀式を確定した直後に、元々起ころうとしていた処理(儀式の提示)をやり直すために使う。
    @State var pendingAfterJapanIntro: (() -> Void)?
    /// バージョンに紐づくチュートリアルとは独立に、「日本」を記録する儀式を見せたかどうかを覚える。
    /// アプリを以前から使っているユーザーにも一度は見せたいため、チュートリアルの表示有無に関係なく
    /// このフラグ単独で判定する。
    @AppStorage("japan.hasRecorded") var hasRecordedJapan = false
    /// municipalities/savedPlacesが実際に変わった時だけ計算し直す。ピン選択などのUI操作のたびに
    /// 全市区町村(1,898件)を集計し直すと体感できるラグになるため、bodyでは計算しない。
    @State var progressSnapshot: MapProgressSnapshot?
    @State var summary = ExplorationSummary(prefectures: [], eligibleCodes: [])
    /// 地図に描く政令指定都市の訪問状況。summaryと同じ時だけ計算し直す。
    @State var mapColors = MapProgressColors()
    /// バッジの進み具合と獲得記録。summaryと同じ時だけ評価し直す。シート内の画面へはenvironmentで渡す。
    @State private(set) var badgeStore = BadgeStore()
    /// シェアし終えた回数。シェア画面が`ShareCompletionCounter`で増やし、ここではバッジの評価にだけ使う。
    @AppStorage(ShareCompletionCounter.storageKey) var completedShareCount = 0
    /// 長押しの操作をどこまで見つけたか(`HiddenGestureProgress`、0〜3)。長押しを終えるたびに上げ、バッジの評価にだけ使う。
    @AppStorage(HiddenGestureProgress.storageKey) var hiddenGestureLevel = 0
    /// 1.8.1 (1)で長押しから詳細を開いた回数。もう増やさず、ブロンズの引き継ぎにだけ読む。
    @AppStorage(HiddenGestureProgress.legacyDetailOpenCountKey) var legacyLongPressDetailOpenCount = 0
    /// 今の長押しで浮かせた段(浮かせた順)。指を離したら`hiddenGestureLevel`に反映する。
    @State var currentPressLiftedKinds: [LiftedArea.Kind] = []
    /// 地図の上に出しているバッジ獲得の知らせ。nilなら出していない。
    @State var badgeAnnouncement: BadgeAnnouncement?
    /// 知らせの「シェアする」から開いたバッジのシェア画面。知らせは数秒で消えるので、シェア画面はここで持つ。
    @State var sharingBadge: BadgeShareRequest?
    /// 都道府県・政令指定都市の節目(25/50/75/100%・全区制覇)の知らせ。summaryと同じ時だけ評価し直す。
    @State private(set) var shareMilestoneStore = ShareMilestoneStore()
    /// 地図の上に出している節目の知らせ。nilなら出していない。
    @State var shareMilestone: ShareMilestone?
    /// 節目の知らせの「シェアする」から開いたシェア画面の範囲。nilなら開いていない。
    @State var shareMilestoneScope: ShareScope?

    /// フッターと画面下端(セーフエリア)の間の余白。
    /// フッターは「旅の記録」の1行(MapRecordsSummaryRow)の高さで、現在地の取得中・取得失敗の行
    /// (MapLocationStatusRow)も同じ1行の形にそろえてある。状態が切り替わるたびにフッターが伸び縮みして
    /// 地図が揺れないようにするため、行数を増やす表示はここに置かない。
    /// 再記録の保存中・完了後もボタンの見た目が変わるだけで行は増やさない(`MapViewModel.Operation.statusText`参照)。
    static let footerBottomPadding: CGFloat = 4

    /// 地図を目的地へ寄せるカメラアニメーションの長さ。再記録の吹き出しは、この移動が終わってから出す。
    static let focusAnimationDuration: TimeInterval = 0.35
    /// 再記録の完了から吹き出しを出すまでの待ち時間。保存完了と同時に始まる`focusMap`の移動が
    /// 終わってから出す。移動完了を`onMapCameraChange`で待たないのは、再記録は同じ場所で行うことが多く、
    /// カメラが実際には動かず完了通知が来ないことがあるため。
    private static var rerecordCalloutDelay: Duration { .seconds(focusAnimationDuration) + .milliseconds(50) }
    /// 吹き出しを見せておく時間。
    private static let rerecordCalloutDuration: Duration = .milliseconds(2500)
    /// 吹き出しを透明にしてから取り除くまでの時間(フェードの長さ)。
    private static let rerecordDismissDuration: TimeInterval = 0.2

    var selectedPlace: SavedPlace? {
        guard let selectedPlaceID else { return nil }
        return savedPlaces.first { $0.persistentModelID == selectedPlaceID }
    }

    var isCurrentPlaceVisited: Bool {
        guard let code = viewModel.currentVisit?.municipality.code else { return false }
        return savedPlaces.contains { $0.municipality?.code == code }
    }

    /// 再記録ボタンの見た目。状態としては持たず、「保存中か」(viewModel.operation)と
    /// 「更新済みを見せている最中か」(ceremony.rerecordConfirmation)から毎回計算する。
    var rerecordButtonPhase: MapRerecordButtonPhase {
        if viewModel.isRerecording { return .recording }
        switch ceremony.rerecordConfirmation?.stage {
        case .updated, .showingCallout:
            return .updated
        // 吹き出しを消し始めた時点でボタンは「再記録」に戻し、次の再記録を受け付ける。
        case .dismissing, nil:
            return .idle
        }
    }

    /// フッターを出してよいか。「日本」の儀式が済むまでは出さない(記録の入口は儀式に任せる)。
    var isFooterVisible: Bool {
        isActive && hasRecordedJapan
    }

    /// 現在地の区域の脈打ちを止めるべき状態か。変わるたびに演出側へ伝え、脈打ちの途中なら止めさせる。
    private var pulseEnvironment: CurrentAreaPulseEnvironment {
        CurrentAreaPulseEnvironment(
            reduceMotion: reduceMotion,
            isSceneActive: scenePhase == .active,
            isSheetExpanded: sheets.isSheetExpanded,
            hasSelectedPlace: selectedPlaceID != nil,
            isPresentingCeremony: ceremony.isPresentingCeremony,
            isNationwideDisplay: progressPage == .prefectures,
            isJapanIntroPending: !hasRecordedJapan
        )
    }

    /// 移動中に市区町村が変わったかを自動で確かめてよい状態か(`MapViewModel.monitorMunicipalityChanges`)。
    /// 前面にない間は位置の監視自体を止めて電池を使わない。儀式・誘いのシートを出している間も止め、
    /// シートの文言(どの市区町村か)が表示中に別の場所へ書き換わらないようにする。閉じた後に監視が
    /// 再開すると、最初に届いた位置でまとめて判定し直すので、その間の移動も取りこぼさない。
    /// 現在地が一度も取れていない(許可が無い等)間は、起動時の取得・現在地ボタンに任せる。
    /// 儀式・誘いのシートを新しく足したら、ここの条件にも加えること。
    private var canMonitorMunicipalityChanges: Bool {
        isActive && scenePhase == .active && hasRecordedJapan && !municipalities.isEmpty
            && viewModel.currentLocation != nil
            && !ceremony.isPresentingVisit
    }

    var travelArrival: MapSheetState.TravelArrival? {
        guard let destination = sheets.pendingTravel else { return nil }
        return MapSheetState.arrival(
            code: destination.code,
            isRecorded: savedPlaces.contains { $0.municipality?.code == destination.code },
            currentCode: viewModel.currentVisit?.municipality.code,
            deferredCode: ceremony.deferredCode,
            isLocating: viewModel.locationIssue == nil && viewModel.errorMessage == nil
        )
    }

    var canOpenTravelDetail: Bool {
        travelArrival != nil && travelArrival != .wait && scenePhase == .active && isFooterVisible
            && isMasterReady && !municipalities.isEmpty && !ceremony.isPresentingVisit
            && sharingBadge == nil && shareMilestoneScope == nil && areaEffect.phase != .placing
    }

    var body: some View {
        // 横に広い画面では旅の記録を地図の左に並べる(`MapSidePanelLayout`)。欄の有無で地図の位置(子の並び)が
        // 変わらないよう、地図は常にHStackの2番目に置く。地図が作り直されると区域のポリゴンを読み込み直すため。
        HStack(spacing: 0) {
            if sheets.usesSidePanel, let sidePanel {
                recordsSidePanel
                    .frame(width: sidePanel.panelWidth)
                    // 半分折ったときは折り目の幅だけ欄の色で埋め、地図を折り目の右から始める。
                    .padding(.trailing, sidePanel.foldWidth)
                    .background(Pop.paper.ignoresSafeArea())
                    .transition(.move(edge: .leading))
            }
            mapContent
        }
        // 幅・向き・折り目だけで決まる値にしてあるので、キーボードの出入りで高さが変わっても描き直さない。
        // 折り目(ReservedRegion)は大きさが変わらないまま現れたり消えたりするので、onGeometryChangeではなく
        // GeometryReaderで読む(Appleの例と同じ)。背景の透明なビューで読むので、読み直しても地図は描き直さない。
        .background {
            GeometryReader { proxy in
                Color.clear.onChange(
                    of: MapSidePanelLayout.geometry(forContainer: proxy.size, fold: MapSidePanelLayout.verticalFold(in: proxy)),
                    initial: true
                ) { _, geometry in
                    sidePanel = geometry
                }
            }
        }
        .onChange(of: usesSidePanel, initial: true) { _, usesSidePanel in
            sheets.setUsesSidePanel(usesSidePanel)
        }
    }

    /// 旅の記録を地図の横の欄に出す広さか。iPhone Duoの開閉やiPadの回転で切り替わる。
    private var usesSidePanel: Bool {
        MapSidePanelLayout.usesSidePanel(horizontalSizeClass: horizontalSizeClass, geometry: sidePanel)
    }

    private var mapContent: some View {
        mapLayer(prefecture: headerPrefecture, summary: summary)
            .onOpenURL { url in
                if TravelDetailLink.opensTrip(url) {
                    showMap()
                    sheets.isTripGuidePending = true
                    return
                }
                guard let destination = TravelDetailLink.destination(from: url) else { return }
                sheets.isTripGuidePending = false
                sheets.pendingTravel = destination
            }
            .modifier(MapOpenRequest(open: showMap))
            .onChange(of: [canOpenTravelDetail, travelArrival == .invite]) { _, ready in
                if ready.contains(true) { openTravelDetailIfReady() }
            }
            .task { await silhouetteStore.loadJapanMapIfNeeded() }
            // 現在地の都道府県が変わったら、その県の市区町村の地図を用意する。
            .task(id: headerPrefecture?.code) {
                guard let code = headerPrefecture?.code else { return }
                await silhouetteStore.loadPrefectureMapIfNeeded(code: code)
            }
            .task { await areaEffect.monitorLowPowerMode() }
            .task {
                for await _ in NotificationCenter.default.notifications(named: UIApplication.didReceiveMemoryWarningNotification) {
                    await puzzleStore.releaseUnusedMemory()
                }
            }
            // 単なる再訪問の更新は達成ではないため、「押した操作が届いた」程度の軽い触覚に留め、保存の完了で鳴らす。
            // 初訪問・節目・都道府県の記録は、地図の区域が「光る」段階に合わせて演出側(areaEffect)が鳴らす。
            .sensoryFeedback(trigger: viewModel.successFeedback) { _, _ in
                viewModel.result?.kind == .update ? .impact(weight: .light) : nil
            }
            // 節目(25/50/75/100%)達成・都道府県の記録は.levelChange、初訪問は.successで、報酬の違いを体で伝える
            // (種類の決め方は`MapAreaPlacementPolicy`)。
            .sensoryFeedback(trigger: areaEffect.hapticTrigger) { _, trigger in trigger?.haptic.sensoryFeedback }
            // 「日本」の記録は、市区町村の節目と同じくアプリ内で最も重い達成として扱う。
            // SensoryFeedbackの標準にはこれより強い「達成」の触覚が無く、Core Hapticsで独自パターンを
            // 作るほどの差ではないため、節目と同じ.levelChangeにそろえる。
            // 日本はフラグがfalse→trueになった時(記録ボタンを押した時)だけ鳴らす。
            .sensoryFeedback(.levelChange, trigger: hasRecordedJapan) { _, newValue in newValue }
            .sensoryFeedback(.error, trigger: viewModel.errorFeedback)
            .sensoryFeedback(.selection, trigger: selectedPlaceID) { _, newValue in newValue != nil }
            // 効果音は上の触覚と同じ瞬間に鳴らす。onChangeをここに並べると型検査が重くなりすぎるのでまとめる。
            .modifier(MapSoundFeedback(
                updateCount: viewModel.result?.kind == .update ? viewModel.successFeedback : 0,
                areaTrigger: areaEffect.hapticTrigger,
                hasRecordedJapan: hasRecordedJapan,
                selectedPlaceID: selectedPlaceID,
                isInvitationPresented: ceremony.isMunicipalityInvitationPresented
            ))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: viewModel.successFeedback)
            .overlay(alignment: .bottom) {
                if isFooterVisible {
                    footer
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.25), value: isFooterVisible)
            // 獲得の知らせはフッターのすぐ上に小さく出す。地図の操作や移動中の利用を止めないよう、画面は暗くしない。
            .overlay(alignment: .bottom) {
                if let badgeAnnouncement {
                    BadgeUnlockBanner(
                        announcement: badgeAnnouncement,
                        statuses: badgeStore.statuses,
                        showBadges: showBadgesFromAnnouncement,
                        dismiss: dismissBadgeAnnouncement,
                        share: shareBadgeFromAnnouncement
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, camera.footerHeight + Self.footerBottomPadding + 12)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
            .reviewRequest(
                reviewRequestGate,
                isAvailable: isActive && !sheets.isSheetExpanded && !sheets.isSettingsPresented
                    && !ceremony.isPresentingVisit && sharingBadge == nil && shareMilestoneScope == nil
                    && selectedPlaceID == nil && areaLift.liftedArea == nil && !viewModel.isBusy
                    && viewModel.locationIssue == nil,
                hasAnnouncement: badgeAnnouncement != nil || badgeStore.pendingAnnouncement != nil
                    || shareMilestone != nil || shareMilestoneStore.nextAnnouncement != nil
            )
            .laterTips(
                laterTipGate,
                canPresent: canPresentShareMilestone && shareMilestoneStore.nextAnnouncement == nil
                    && !reviewRequestGate.isPending && selectedPlaceID == nil
                    && viewModel.locationIssue == nil && mapTravel?.place == nil,
                visitedMunicipalityCount: recordedMunicipalityCount,
                hiddenGestureLevel: hiddenGestureLevel,
                bottomPadding: camera.footerHeight + Self.footerBottomPadding + 12
            )
            .task(id: BadgeAnnouncementTrigger(
                canPresent: canPresentBadgeAnnouncement, pending: badgeStore.pendingAnnouncement
            )) {
                await presentBadgeAnnouncementWhenCalm()
            }
            .sheet(item: $sharingBadge) { request in
                if let status = badgeStore.status(for: request.id) {
                    BadgeShareSheet(status: status)
                }
            }
            .modifier(ShareMilestonePresentation(
                store: shareMilestoneStore,
                canPresent: canPresentShareMilestone,
                bottomPadding: camera.footerHeight + Self.footerBottomPadding + 12,
                silhouetteStore: silhouetteStore,
                milestone: $shareMilestone,
                shareScope: $shareMilestoneScope
            ))
            .sheet(isPresented: $sheets.isSheetExpanded) {
                sheetContent()
            }
            // 「日本」の儀式だけはフッターより先に出るため、フッターではなくここに付ける。
            .sheet(isPresented: $ceremony.isJapanIntroPresented) {
                JapanFirstVisitSheet(locationIssue: viewModel.locationIssue, confirm: confirmJapanIntro)
                    // 実測して追従させると、表示アニメーション中の高さ補正と画像到着時の伸長でシートが
                    // 2回動き、そのたびに地図を含むMapScreen全体が再評価されて表示が重くなるため固定にする。
                    .presentationDetents([.height(JapanFirstVisitSheet.presentationHeight)])
                    // 横の幅が広い画面では高さの段が効かないので、中身の高さに合わせる(`MeasuredSheetHeight`と同じ)。
                    .frame(idealHeight: JapanFirstVisitSheet.presentationHeight)
                    .presentationSizing(.form.fitted(horizontal: false, vertical: true))
                    // 儀式シートの背景は白にそろえる(以前は儀式ごとに薄い色を付けていた)。色はアイコンとボタンで出す。
                    .presentationBackground(Pop.paper)
                    // ボタン(confirm)以外では閉じられないようにする。
                    .interactiveDismissDisabled()
            }
            .onChange(of: selectedPlaceID) { _, _ in handleSelectionChange() }
            .onChange(of: sheets.isSheetExpanded) { _, isExpanded in handleExpansionChange(isExpanded) }
            .background {
                if isMasterReady {
                    MapProgressObserver(
                        municipalities: municipalities, savedPlaces: savedPlaces,
                        visitedPrefectures: visitedPrefectures, snapshot: $progressSnapshot
                    )
                    .equatable()
                    .allowsHitTesting(false)
                }
            }
            .onChange(of: progressSnapshot) { previous, current in
                guard let current else { return }
                if previous?.input != current.input { refreshSummary(current.input) }
                refreshBadges()
            }
            // シェア画面(シートの上)でシェアし終えると増える。旅のおすそわけの知らせは、シートを閉じて落ち着いてから出る。
            .onChange(of: completedShareCount) { _, _ in
                refreshBadges()
                // シェアし終えた満足の区切り。シートを閉じて地図に戻ってから評価を依頼する。
                reviewRequestGate.momentDidFinish(.share, visitedMunicipalityCount: recordedMunicipalityCount)
            }
            // 長押しを終えると上がる。かくし技、みっけ！の知らせは、地図が落ち着いてから(詳細を開いたならシートを閉じてから)出る。
            .onChange(of: hiddenGestureLevel) { _, _ in refreshBadges() }
            .onChange(of: viewModel.currentVisit?.municipality.code) { _, code in
                // 県の記録を見送って同じ県内の別の街へ移ると、県コードは変化しない。
                // 街が確定した時点で見送りを更新し、県と街の両方を再判定する。
                ceremony.updateDestination(code)
                handlePrefectureVisitChange()
                handleMunicipalityVisitChange(pulsesFirst: true)
            }
            .onChange(of: pulseEnvironment, initial: true) { _, environment in
                areaEffect.updatePulseEnvironment(environment)
            }
            .onChange(of: scenePhase) { _, phase in
                // バックグラウンドでは演出を見届けられないので、落ち着いた見た目に戻しておく。
                // お祝いシートは演出を待っている側(saveVisit)がこの後に出す。
                if phase == .background {
                    areaEffect.settleImmediately()
                } else if phase == .active, isActive, !municipalities.isEmpty,
                          viewModel.needsLocationRefreshOnReturn {
                    // 再取得でcurrentVisitとresultが消えると、表示中の誘いやお祝いが空になる。
                    // 日本のシートは権限の案内から復帰したときだけ、そのまま再取得できる。
                    guard !ceremony.isPresentingVisit ||
                            (ceremony.isJapanIntroPresented && viewModel.locationIssue != nil) else { return }
                    refreshLocation()
                }
            }
            // 再記録の「更新済み」→吹き出し→消える、の段階を1本のタスクで進める。確認が置き換わった(idが変わった)・
            // 途中で取り消された(nilになった)時は、このタスクごとキャンセルされて古い段階を進めない。
            .task(id: ceremony.rerecordConfirmation?.id) {
                guard ceremony.rerecordConfirmation != nil else { return }
                do {
                    try await Task.sleep(for: Self.rerecordCalloutDelay)
                    ceremony.rerecordConfirmation?.stage = .showingCallout
                    try await Task.sleep(for: Self.rerecordCalloutDuration)
                    withAnimation(.easeOut(duration: Self.rerecordDismissDuration)) {
                        ceremony.rerecordConfirmation?.stage = .dismissing
                    }
                    try await Task.sleep(for: .seconds(Self.rerecordDismissDuration))
                    ceremony.rerecordConfirmation = nil
                } catch {
                    // Task.sleepが投げるのはキャンセルだけ。キャンセルした側(取り消し・置き換え)が状態を
                    // 決め直しているので、ここで続きの段階を進めたり状態を触ったりしない。
                    return
                }
            }
            .task(id: InitialLocationTrigger(isActive: isActive, municipalityCount: municipalities.count)) {
                guard isActive, !municipalities.isEmpty, viewModel.currentVisit == nil else { return }
                // シート提示アニメーションと、位置情報が未確定の場合に走るOS標準の許可ダイアログが
                // 同時に出ると見た目が競合するため、他の儀式シート遷移と同じ350msだけ間を置く。
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled else { return }
                var hasFocusedOnLocation = false
                await viewModel.refresh(municipalities: municipalities) { location in
                    // 住所の確認(通信で数秒かかることがある)を待たず、座標が分かった時点で地図を寄せる。
                    // 市区町村が分かるまで地図が動かないと、起動直後に長く待たされているように見えるため。
                    hasFocusedOnLocation = true
                    // 「日本」の儀式は、現在地へ地図を動かし終えてから出す。先に地図で自分の居場所を見せてから
                    // 迎えることで、「今いるこの場所から旅が始まる」ことが伝わるようにする。
                    // 位置の取得(許可ダイアログへの応答を含む)を待ってから出すので、ダイアログとも競合しない。
                    // 住所の確認より先に儀式が出ることがあるが、市区町村が分かった後の誘いは
                    // `performAfterJapanIntro`が儀式の後まで預かる。
                    waitForMapToSettleBeforeJapanIntro(at: location.coordinate)
                    focusMap(on: location.coordinate)
                }
                // idが変わって走り直す場合は、新しい方の実行に儀式の提示を任せる。
                guard !Task.isCancelled else { return }
                focusLaunchMapOnCurrentMunicipality()
                if !hasFocusedOnLocation {
                    // 許可されなかった・取得に失敗した場合も、儀式を出さないとフッターが出ないまま残るため提示する。
                    presentJapanIntroIfNeeded()
                }
            }
            .task(id: canMonitorMunicipalityChanges) {
                guard canMonitorMunicipalityChanges else { return }
                await viewModel.monitorMunicipalityChanges(municipalities: municipalities)
            }
            .task(id: viewModel.currentVisit?.municipality.code) {
                guard let municipality = viewModel.currentVisit?.municipality else { return }
                // どちらの表示に切り替えてもすぐ寄せられるよう、市区町村と都道府県の両方を先に用意しておく。
                await puzzleStore.prepareFocusRect(forMunicipality: municipality.code, prefectureCode: municipality.prefectureCode)
                await puzzleStore.prepareFocusRect(forPrefecture: municipality.prefectureCode)
            }
            .onDisappear {
                camera.cancel()
                sheets.cancelPending()
                ceremony.cancel()
                pendingAfterJapanIntro = nil
                actionTask?.cancel()
                pressedAreaNameHideTask?.cancel()
                areaNarrowingTask?.cancel()
                areaLift.drop(returnsToPlace: false)
                areaEffect.settleImmediately()
            }
            // 地図の高さは、この画面のいちばん外側で測る(1.8.0 (21))。
            // (20)までは地図そのもの(下の余白`safeAreaPadding`の内側)で測っていた。内側の枠は余白の分だけ縮むうえ、
            // 詳細表示中は余白(`mapBottomInset`)がこの高さの半分なので、「高さが縮む→余白が減る→高さが伸びる→…」と
            // 互いに書き換え合い、そのたびに地図(区域のポリゴン)ごと描き直していた。キーボードの出入りで高さが変わると、
            // 小数の端数で2つの値を行き来したまま止まらず、シェア画面のスポットのカスタム入力で固まって落ちた(実機のログで確認)。
            // いちばん外側の枠は親(画面)が決めるので、中の余白に左右されない。`MapFullFrameRect`の「地図のビュー全体の高さ」もこれ。
            // 念のため1pt単位に丸め、小数の端数だけの変化では描き直さない。
            // なお、ここに`.ignoresSafeArea(.keyboard)`を付けると、シートの裏のこの画面の高さがキーボードの出入りで
            // 何度も少しずつ変わり(シミュレータで4回)、かえって描き直しが増えた。付けなければ出入りごとに1〜2回で決まる。
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.height.rounded()
            } action: { height in
                camera.mapHeight = height
            }
    }
}

/// 地図画面の状態の変化に合わせて効果音を鳴らす。場面の区別は触覚と同じ(`MapAreaHaptic`)にそろえる。
private struct MapSoundFeedback: ViewModifier {
    /// 再訪問の更新が完了するたびに増える値。更新以外の結果では0。
    let updateCount: Int
    let areaTrigger: MapAreaHapticTrigger?
    let hasRecordedJapan: Bool
    let selectedPlaceID: PersistentIdentifier?
    let isInvitationPresented: Bool

    @Environment(SoundController.self) private var soundController: SoundController?

    func body(content: Content) -> some View {
        content
            .onChange(of: updateCount) { _, newValue in
                if newValue > 0 {
                    soundController?.play(.record)
                }
            }
            .onChange(of: areaTrigger) { _, trigger in
                if let trigger {
                    soundController?.play(trigger.haptic.soundEffect)
                }
            }
            .onChange(of: hasRecordedJapan) { _, newValue in
                if newValue {
                    soundController?.play(.celebration)
                }
            }
            .onChange(of: selectedPlaceID) { _, newValue in
                if newValue != nil {
                    soundController?.play(.tap)
                }
            }
            .onChange(of: isInvitationPresented) { _, isPresented in
                if isPresented {
                    soundController?.play(.celebration)
                }
            }
    }
}

/// 初回の現在地取得を始め直すきっかけ。画面が有効になった時(チュートリアルを閉じた等)と、
/// マスタが読み込まれて市区町村が揃った時のどちらでも走らせる。
private struct InitialLocationTrigger: Equatable {
    let isActive: Bool
    let municipalityCount: Int
}

/// 再記録の完了を見せている間の状態。段階はMapScreenの`.task(id:)`が時間の経過で進める。
struct MapRerecordConfirmation {
    enum Stage {
        /// ボタンだけ「更新済み」。地図が再記録した場所へ動き終わるのを待っている。
        case updated
        /// ボタンは「更新済み」のまま、ピンの上に吹き出しを出している。
        case showingCallout
        /// ボタンは「再記録」に戻し、吹き出しを透明にしている。フェードが終わったら確認ごと取り除く。
        case dismissing
    }

    /// 連続して再記録した時に、前回分の段階を進めるタスクを確実に打ち切るための識別子(.task(id:)に使う)。
    let id = UUID()
    let placeID: PersistentIdentifier
    let placeName: String
    var stage: Stage = .updated
}

/// バッジ獲得の知らせを出すか確かめ直すきっかけ。出せる状態になった時と、まだ見せていない獲得が変わった時に走らせる。
private struct BadgeAnnouncementTrigger: Equatable {
    let canPresent: Bool
    let pending: BadgeAnnouncement?
}

#Preview {
    MapScreen().modelContainer(for: [SavedPlace.self, Municipality.self, VisitedPrefecture.self], inMemory: true)
}

/// 知らせから開くバッジのシェア画面。`sheet(item:)`に渡すための入れ物。
struct BadgeShareRequest: Identifiable {
    let id: BadgeID
}

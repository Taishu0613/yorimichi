import MapKit
import SwiftData
import SwiftUI

struct MapScreen: View {
    /// マスタ準備中・チュートリアル表示中はfalse。ContentViewは初期化の重さを先に済ませるため、
    /// それらの裏でもMapScreenを生成しておく。falseの間はシートの提示も現在地取得(位置情報の
    /// 許可ダイアログ)も始めない。出してしまうと手前の読み込み画面やチュートリアルをシートが覆う。
    var isActive = true
    /// 市区町村の初訪問のお祝いシートを閉じたとき(みどころへ進んだときを除く)に呼ぶ。
    /// 最初の記録を終えた区切りで、ContentViewが通知の案内や星評価のお願いを出すために使う。
    /// 渡すのは閉じた時点で記録している市区町村の数。
    var onFirstVisitCelebrationFinished: (_ visitedMunicipalityCount: Int) -> Void = { _ in }

    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Query(sort: \SavedPlace.savedAt, order: .reverse) private var savedPlaces: [SavedPlace]
    @Query(Municipality.summaryDescriptor()) private var municipalities: [Municipality]
    @Query private var visitedPrefectures: [VisitedPrefecture]

    /// 現在地が分かるまでは前回見ていた範囲を見せる(`MapRegionMemory`参照)。初回起動などで無ければ従来どおり自動。
    @State private var cameraPosition: MapCameraPosition = .userLocation(
        followsHeading: false,
        fallback: MapRegionMemory.load().map { .region($0) } ?? .automatic
    )
    @State private var viewModel = MapViewModel()
    /// 市区町村ポリゴン(パズルのピース)の形。訪問済みかどうかはsavedPlacesから都度求める。
    @State private var puzzleStore = MunicipalityPuzzleStore()
    /// 踏破率ヘッダーやシート内の進捗に添える小さな地図。シート内の画面へはenvironmentで渡す。
    @State private var silhouetteStore = SilhouetteMapStore()
    /// 地図の区域に重ねる演出(記録したときの「はまる」演出・未訪問の区域の脈打ち)と、その触覚。
    @State private var areaEffect = MapAreaEffectController()
    /// 記録した場所のピンを地図に出すか。塗り分けを見たいときに隠せるようにする。
    /// 次回起動時も同じ表示で始められるよう端末に保存する(表示の好みなのでSwiftDataには持たない)。
    @AppStorage("map.showsPlacePins") private var showsPlacePins = true
    /// 地図の交通の表示(道路/線路)。ピンの表示と同じく端末に保存し、次回起動時も同じ表示で始める。
    @AppStorage("map.transportLayer") private var transportLayer: MapTransportLayer = .roads
    /// ユーザーが選んだ踏破率ヘッダーのページ。地図の塗り分けも連動させるため、ヘッダーではなくここで持つ。
    /// 次回起動時も同じ表示で始められるよう端末に保存する。初期値は従来どおり全国(都道府県)ページ。
    /// 実際に表示するページは`progressPage`を参照すること。
    @AppStorage("map.progressPage") private var preferredProgressPage: MapProgressPage = .prefectures
    @State private var selectedPlaceID: PersistentIdentifier?
    /// 地図を長押しした区域の名前。指を離した後、吹き出しで少しの間だけ出す(`handleMapLongPress`)。
    /// 押している間の吹き出しは、浮かせた区域と一緒に`MapLiftedAreaOverlay`が描く。
    @State private var pressedAreaName: PressedAreaName?
    /// 長押しで浮かせている区域と、浮かせてからの指の移動量。上へスワイプするとその区域の詳細を開く(`handleMapLongPress`)。
    @State private var areaLift = MapAreaLiftController()
    /// 政令指定都市まるごとを浮かせたあと、押し続けたら指の下の区に切り替える待ち(`narrowToWardAfterHolding`)。
    @State private var areaNarrowingTask: Task<Void, Never>?
    /// 区域名の吹き出しを消すまでの待ち。続けてタップしたら取り消して、最後のタップから数え直す。
    @State private var pressedAreaNameHideTask: Task<Void, Never>?
    @State private var actionTask: Task<Void, Never>?
    @State private var focusTask: Task<Void, Never>?
    /// 区域へ寄せる移動の準備中に止まったカメラの範囲では、ピースを入れ替えない(`MapAreaFocusGate`)。
    @State private var areaFocusGate = MapAreaFocusGate()
    /// 最後にカメラが止まった時の表示範囲。区域へ寄せるアニメーションの長さを、そこからの変化量で決めるために使う。
    @State private var visibleMapRect: MKMapRect?
    @State private var mapHeight: CGFloat = 0
    /// 地図の横幅(pt)。表示範囲と合わせて縮尺(1ptあたりのm)を求めるために使う。
    @State private var mapWidth: CGFloat = 0
    /// ヘッダー(進捗カード+現在地バッジ/戻るボタンの行)の実測高さ。MapKit標準のコンパス/スケール表示が
    /// ここに被らないよう、Mapのセーフエリアをこの分だけ広げる。
    @State private var headerOverlayHeight: CGFloat = 0
    @State private var sheetDetent: PresentationDetent = .large
    /// 旅の記録のシートを開いているか。閉じている間は地図の下にフッター(旅の記録のバー+設定ボタン)だけを浮かせる。
    /// 以前はシートを常に出したまま1行の高さに折りたたんでいたが、シートは1枚のガラスの面にしかならず、
    /// Apple Musicのタブバーのように旅の記録と設定を別々のガラスに分けられないため、閉じたときはフッターに任せる。
    @State private var isSheetExpanded = false
    /// フッターの実測高さ。地図のセーフエリアをこの分だけ空け、法的表示とカメラの中心をフッターの上に収める。
    @State private var footerHeight: CGFloat = MapCurrentPlaceCard.barHeight
    @State private var sheetPath: [MapSheetRoute] = []
    @State private var isJapanIntroPresented = false
    @State private var isPrefectureIntroPresented = false
    @State private var isMunicipalityInvitationPresented = false
    @State private var isMunicipalityCelebrationPresented = false
    /// フッター右端の歯車から開く設定画面。開いている間は儀式・誘いのシートを出さず、閉じた時に回収する。
    @State private var isSettingsPresented = false
    /// 都道府県・市区町村どちらの初訪問儀式よりも先に実行したい処理を一時的に預かる。
    /// 日本の儀式を確定した直後に、元々起ころうとしていた処理(儀式の提示)をやり直すために使う。
    @State private var pendingAfterJapanIntro: (() -> Void)?
    /// 「日本」の儀式を出す前に、地図のカメラが移動し終えるのを待っている目的地。nilなら待っていない。
    @State private var japanIntroCameraTarget: CLLocationCoordinate2D?
    /// バージョンに紐づくチュートリアルとは独立に、「日本」を記録する儀式を見せたかどうかを覚える。
    /// アプリを以前から使っているユーザーにも一度は見せたいため、チュートリアルの表示有無に関係なく
    /// このフラグ単独で判定する。
    @AppStorage("japan.hasRecorded") private var hasRecordedJapan = false
    /// 各儀式シートの実測高さ。Wikipedia画像が非同期で後から差し込まれて縦に伸びるため、
    /// 固定値ではなく実測してシートの高さに反映する(初期値は画像0枚の時の見た目に合わせてある)。
    /// 「日本」の儀式シートだけは帯の場所を最初から確保した固定の高さにしている(presentationHeight参照)。
    @State private var prefectureIntroHeight: CGFloat = 340
    /// 再記録の完了を「更新済み」ボタンとピンの吹き出しで見せている間の状態。nilなら見せていない。
    /// 保存中かどうかはMapViewModel.operationが持ち、ここは完了後の表示だけを持つ。表示してよいかが
    /// シートの展開・ピンの選択というこの画面の状態に依存するため、ViewModelではなくここで持つ。
    @State private var rerecordConfirmation: MapRerecordConfirmation?
    @State private var municipalityInvitationHeight: CGFloat = 360
    @State private var municipalityCelebrationHeight: CGFloat = 360
    /// municipalities/savedPlacesが実際に変わった時だけ計算し直す。ピン選択などのUI操作のたびに
    /// 全市区町村(1,898件)を集計し直すと体感できるラグになるため、bodyでは計算しない。
    @State private var summary = ExplorationSummary(prefectures: [], eligibleCodes: [])
    /// 地図に描く政令指定都市の訪問状況。summaryと同じ時だけ計算し直す。
    @State private var designatedCityMapState = DesignatedCityMapState.empty
    /// バッジの進み具合と獲得記録。summaryと同じ時だけ評価し直す。シート内の画面へはenvironmentで渡す。
    @State private var badgeStore = BadgeStore()
    /// シェアし終えた回数。シェア画面が`ShareCompletionCounter`で増やし、ここではバッジの評価にだけ使う。
    @AppStorage(ShareCompletionCounter.storageKey) private var completedShareCount = 0
    /// 長押しの操作をどこまで見つけたか(`HiddenGestureProgress`、0〜3)。長押しを終えるたびに上げ、バッジの評価にだけ使う。
    @AppStorage(HiddenGestureProgress.storageKey) private var hiddenGestureLevel = 0
    /// 1.8.1 (1)で長押しから詳細を開いた回数。もう増やさず、ブロンズの引き継ぎにだけ読む。
    @AppStorage(HiddenGestureProgress.legacyDetailOpenCountKey) private var legacyLongPressDetailOpenCount = 0
    /// 今の長押しで浮かせた段(浮かせた順)。指を離したら`hiddenGestureLevel`に反映する。
    @State private var currentPressLiftedKinds: [LiftedArea.Kind] = []
    /// 地図の上に出しているバッジ獲得の知らせ。nilなら出していない。
    @State private var badgeAnnouncement: BadgeAnnouncement?
    /// 知らせの「シェアする」から開いたバッジのシェア画面。知らせは数秒で消えるので、シェア画面はここで持つ。
    @State private var sharingBadge: BadgeShareRequest?
    /// 都道府県・政令指定都市の節目(25/50/75/100%・全区制覇)の知らせ。summaryと同じ時だけ評価し直す。
    @State private var shareMilestoneStore = ShareMilestoneStore()
    /// 地図の上に出している節目の知らせ。nilなら出していない。
    @State private var shareMilestone: ShareMilestone?
    /// 節目の知らせの「シェアする」から開いたシェア画面の範囲。nilなら開いていない。
    @State private var shareMilestoneScope: ShareScope?

    /// フッターと画面下端(セーフエリア)の間の余白。
    /// フッターは「旅の記録」の1行(MapRecordsSummaryRow)の高さで、現在地の取得中・取得失敗の行
    /// (MapLocationStatusRow)も同じ1行の形にそろえてある。状態が切り替わるたびにフッターが伸び縮みして
    /// 地図が揺れないようにするため、行数を増やす表示はここに置かない。
    /// 再記録の保存中・完了後もボタンの見た目が変わるだけで行は増やさない(`MapViewModel.Operation.statusText`参照)。
    private static let footerBottomPadding: CGFloat = 4

    /// 地図を目的地へ寄せるカメラアニメーションの長さ。再記録の吹き出しは、この移動が終わってから出す。
    private static let focusAnimationDuration: TimeInterval = 0.35
    /// 再記録の完了から吹き出しを出すまでの待ち時間。保存完了と同時に始まる`focusMap`の移動が
    /// 終わってから出す。移動完了を`onMapCameraChange`で待たないのは、再記録は同じ場所で行うことが多く、
    /// カメラが実際には動かず完了通知が来ないことがあるため。
    private static var rerecordCalloutDelay: Duration { .seconds(focusAnimationDuration) + .milliseconds(50) }
    /// 吹き出しを見せておく時間。
    private static let rerecordCalloutDuration: Duration = .milliseconds(2500)
    /// 吹き出しを透明にしてから取り除くまでの時間(フェードの長さ)。
    private static let rerecordDismissDuration: TimeInterval = 0.2

    /// SwiftUIのMapからは地図タイルの描画完了を受け取れないため、カメラの移動完了からこれだけ置いて
    /// 「現在地周辺の地図が読み込まれた」とみなし、「日本」の儀式を出す。
    /// 初回の許可直後は地球儀の視点から現在地まで一気に移動して3D地図の読み込みが集中するため、
    /// 短くすると読み込み中の地図の上でシートの演出が重なって重くなる。
    private static let mapSettleDelay: Duration = .milliseconds(500)
    /// カメラの移動完了が通知されない場合(既に同じ位置を表示していて移動が起きない等)でも、
    /// 「日本」の儀式を必ず出すための待ち時間の上限。
    private static let cameraSettleTimeout: Duration = .seconds(3)
    /// 現在地へ地図を寄せる時の表示範囲(縦横のメートル)。
    private static let focusSpanMeters: CLLocationDistance = 1_200
    /// 記録する区域全体へ地図を寄せるカメラアニメーションの長さ。区域全体まで引くと移動量が大きくなるため、
    /// 現在地へ寄せる移動(`focusAnimationDuration`)より少し長くして急に感じないようにする。
    private static let areaFocusAnimationDuration: TimeInterval = 0.5
    /// 県の形が読み込めなかった時に、記録した場所を中心に見せる範囲(縦横のメートル)。
    private static let prefectureFallbackSpanMeters: CLLocationDistance = 100_000
    /// カメラの移動完了が「現在地への移動」によるものかを判定する許容距離。
    /// Mapは上側のセーフエリアをヘッダー分広げているため、カメラが現在地を中心に合わせても
    /// `context.region.center`とは百数十mずれうる(未計測)。狭い許容距離だと判定を外してタイムアウトまで
    /// 待たされるため、表示範囲の半分まで許容する。初期表示の地球儀視点は数千km離れているので区別できる。
    private static var cameraArrivalTolerance: CLLocationDistance { focusSpanMeters / 2 }


    private var selectedPlace: SavedPlace? {
        savedPlaces.first { $0.persistentModelID == selectedPlaceID }
    }

    /// 塗りつぶすピースの行政区域コード。政令指定都市は区のコードで記録されるため、区のピースがそのまま埋まる。
    private var visitedMunicipalityCodes: Set<String> {
        Set(savedPlaces.compactMap { $0.municipality?.code })
    }

    /// ヘッダーに出す都道府県。ピンを選んでいればその都道府県、なければ現在地の都道府県。
    /// 誘いシートからの保存中は現在地が一旦nilになるため、記録しようとしている市区町村の都道府県を見せ続ける
    /// (`MapViewModel.municipalityBeingSaved`参照)。
    private var headerPrefecture: PrefectureExploration? {
        let municipality = selectedPlace?.municipality ?? viewModel.currentVisit?.municipality
            ?? viewModel.municipalityBeingSaved
        return summary.prefectures.first { $0.code == municipality?.prefectureCode }
    }

    /// 実際に表示するページ。都道府県が不明な間(起動直後の現在地取得中など)は市区町村ページが無いので
    /// 全国ページを見せる。保存済みの選択は書き換えないので、都道府県が分かり次第そちらへ戻る。
    private var progressPage: MapProgressPage {
        headerPrefecture == nil ? .prefectures : preferredProgressPage
    }

    /// ヘッダーの切り替え操作は、表示中のページではなく保存する選択へ書き込む。
    private var progressPageBinding: Binding<MapProgressPage> {
        Binding(
            get: { progressPage },
            set: { page in
                preferredProgressPage = page
                focusTask?.cancel()
                // 切り替えた先の単位(市区町村/都道府県)全体が収まる縮尺へ寄せ直す。
                // ピンを選んでいればそのピンの区域、そうでなければ現在地の区域を基準にする(ヘッダーの表示と同じ基準)。
                if let selectedPlace, let municipality = selectedPlace.municipality {
                    requestAreaFocus(on: municipality, at: selectedPlace.coordinate)
                } else if selectedPlaceID == nil, let municipality = viewModel.currentVisit?.municipality {
                    requestCurrentAreaFocus(municipality)
                }
            }
        )
    }

    /// ヘッダーが都道府県ページのときだけ、都道府県ごとの塗りの段階を返す(nilなら市区町村のパズル表示)。
    /// summaryは47件なので、body評価のたびに組み立て直しても負担にならない。
    private var prefectureConquestLevels: [String: PrefectureConquestLevel]? {
        guard progressPage == .prefectures else { return nil }
        return Dictionary(uniqueKeysWithValues: summary.prefectures.map { ($0.code, PrefectureConquestLevel($0)) })
    }

    /// 全ての市区町村を訪れた都道府県。市区町村のパズル表示で県境を金色にする(1.8.0 (27))。
    private var completedPrefectureCodes: Set<String> {
        Set(summary.prefectures.filter { PrefectureConquestLevel($0) == .complete }.map(\.code))
    }

    /// ストアに読み込ませる境界。都道府県ページでは市区町村を描かないので、重い市区町村ファイルを読まない。
    private var loadingBoundaryMode: BoundaryDisplayMode {
        switch progressPage {
        case .municipalities: .municipalities
        case .prefectures: .prefecturesOnly
        }
    }

    private var isCurrentPlaceVisited: Bool {
        guard let code = viewModel.currentVisit?.municipality.code else { return false }
        return savedPlaces.contains { $0.municipality?.code == code }
    }

    /// 再記録ボタンの見た目。状態としては持たず、「保存中か」(viewModel.operation)と
    /// 「更新済みを見せている最中か」(rerecordConfirmation)から毎回計算する。
    private var rerecordButtonPhase: MapRerecordButtonPhase {
        if viewModel.isRerecording { return .recording }
        switch rerecordConfirmation?.stage {
        case .updated, .showingCallout:
            return .updated
        // 吹き出しを消し始めた時点でボタンは「再記録」に戻し、次の再記録を受け付ける。
        case .dismissing, nil:
            return .idle
        }
    }

    /// ヘッダーに出す「東京都千代田区」のような表記。ピン選択中でも、これは常に実際のGPS現在地を指す。
    private var currentLocationName: String? {
        guard let municipality = viewModel.currentVisit?.municipality else { return nil }
        return "\(municipality.prefectureName)\(municipality.municipalityName)"
    }

    /// この都道府県が(市区町村の記録・都道府県単独の記録のどちらの意味でも)まだ一度も記録されていないか。
    /// 記録済みの市区町村があればその都道府県も既に記録済みなので、再訪問(isCurrentPlaceVisited)のときは必ずfalseになる。
    private var isFirstPrefectureVisit: Bool {
        guard let code = viewModel.currentVisit?.municipality.prefectureCode else { return false }
        let hasMunicipalityRecord = savedPlaces.contains { $0.municipality?.prefectureCode == code }
        let hasExplicitRecord = visitedPrefectures.contains { $0.code == code }
        return !hasMunicipalityRecord && !hasExplicitRecord
    }

    /// ピン、または現在地バッジから詳細を開いているか。どちらも「都道府県 → 詳細」までpathを積んで中段で見せる。
    /// バッジの詳細は地図と並べて見るものではないので含めない(旅の記録と同じ全画面の1段で見せる)。
    private var isShowingDetailRoute: Bool {
        selectedPlace != nil || sheetPath.contains { !$0.isBadge }
    }

    /// 詳細表示中だけ中段を持つ。旅の記録だけを開いたときは全画面の1段にする。
    private var sheetDetents: Set<PresentationDetent> {
        isShowingDetailRoute ? [.medium, .large] : [.large]
    }

    /// 詳細を中段で見ている間は、シートの上に見えている地図も触れるようにする。
    private var backgroundInteraction: PresentationBackgroundInteraction {
        isShowingDetailRoute ? .enabled(upThrough: .medium) : .disabled
    }

    /// フッターを出してよいか。「日本」の儀式が済むまでは出さない(記録の入口は儀式に任せる)。
    private var isFooterVisible: Bool {
        isActive && hasRecordedJapan
    }

    /// シート・フッターに隠れる分。詳細表示中は中段まで上がるので地図の半分を空ける。
    /// フッターを出していない間(「日本」の儀式が済むまで)は地図を全面に使う。
    private var mapBottomInset: CGFloat {
        guard isFooterVisible else { return 0 }
        if isShowingDetailRoute { return mapHeight / 2 }
        return footerHeight + Self.footerBottomPadding
    }

    /// 現在地の区域の脈打ちを止めるべき状態か。変わるたびに演出側へ伝え、脈打ちの途中なら止めさせる。
    private var pulseEnvironment: CurrentAreaPulseEnvironment {
        CurrentAreaPulseEnvironment(
            reduceMotion: reduceMotion,
            isSceneActive: scenePhase == .active,
            isSheetExpanded: isSheetExpanded,
            hasSelectedPlace: selectedPlaceID != nil,
            isPresentingCeremony: isMunicipalityCelebrationPresented || isPrefectureIntroPresented || isJapanIntroPresented,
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
            && !isMunicipalityInvitationPresented && !isMunicipalityCelebrationPresented
            && !isPrefectureIntroPresented && !isJapanIntroPresented
    }

    /// バッジ獲得の知らせを出してよいか。記録の流れ(保存中・地図の演出・儀式や誘いのシート)と旅の記録・設定を
    /// 見ている間は待ち、地図だけが見えている落ち着いた時に出す。シートの下に重ねても見えないためでもある。
    private var canPresentBadgeAnnouncement: Bool {
        isActive && hasRecordedJapan && badgeAnnouncement == nil && sharingBadge == nil
            && shareMilestone == nil && shareMilestoneScope == nil
            && !isSheetExpanded && !isSettingsPresented
            && !isMunicipalityInvitationPresented && !isMunicipalityCelebrationPresented
            && !isPrefectureIntroPresented && !isJapanIntroPresented
            && areaEffect.phase != .placing && !viewModel.isBusy
    }

    /// 節目の知らせを出してよいか。バッジの知らせと同じ落ち着いた時で、バッジの知らせが待っていればそちらを先に出す。
    private var canPresentShareMilestone: Bool {
        canPresentBadgeAnnouncement && badgeStore.pendingAnnouncement == nil
    }

    var body: some View {
        mapLayer(prefecture: headerPrefecture, summary: summary)
            .task { await silhouetteStore.loadJapanMapIfNeeded() }
            // 現在地の都道府県が変わったら、その県の市区町村の地図を用意する。
            .task(id: headerPrefecture?.code) {
                guard let code = headerPrefecture?.code else { return }
                await silhouetteStore.loadPrefectureMapIfNeeded(code: code)
            }
            .task { await areaEffect.monitorLowPowerMode() }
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
                isInvitationPresented: isMunicipalityInvitationPresented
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
                    .padding(.bottom, footerHeight + Self.footerBottomPadding + 12)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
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
                bottomPadding: footerHeight + Self.footerBottomPadding + 12,
                silhouetteStore: silhouetteStore,
                milestone: $shareMilestone,
                shareScope: $shareMilestoneScope
            ))
            .sheet(isPresented: $isSheetExpanded) {
                sheetContent()
            }
            // 「日本」の儀式だけはフッターより先に出るため、フッターではなくここに付ける。
            .sheet(isPresented: $isJapanIntroPresented) {
                JapanFirstVisitSheet(confirm: confirmJapanIntro)
                    // 実測して追従させると、表示アニメーション中の高さ補正と画像到着時の伸長でシートが
                    // 2回動き、そのたびに地図を含むMapScreen全体が再評価されて表示が重くなるため固定にする。
                    .presentationDetents([.height(JapanFirstVisitSheet.presentationHeight)])
                    // 儀式シートの背景は白にそろえる(以前は儀式ごとに薄い色を付けていた)。色はアイコンとボタンで出す。
                    .presentationBackground(Pop.paper)
                    // ボタン(confirm)以外では閉じられないようにする。
                    .interactiveDismissDisabled()
            }
            .onChange(of: selectedPlaceID) { _, _ in handleSelectionChange() }
            .onChange(of: isSheetExpanded) { _, isExpanded in handleExpansionChange(isExpanded) }
            .onChange(of: summaryInputCounts, initial: true) { _, _ in refreshSummary() }
            // シェア画面(シートの上)でシェアし終えると増える。旅のおすそわけの知らせは、シートを閉じて落ち着いてから出る。
            .onChange(of: completedShareCount) { _, _ in refreshBadges() }
            // 長押しを終えると上がる。かくし技、みっけ！の知らせは、地図が落ち着いてから(詳細を開いたならシートを閉じてから)出る。
            .onChange(of: hiddenGestureLevel) { _, _ in refreshBadges() }
            .onChange(of: viewModel.currentVisit?.municipality.prefectureCode) { _, _ in
                handlePrefectureVisitChange()
            }
            .onChange(of: viewModel.currentVisit?.municipality.code) { _, _ in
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
                }
            }
            // 再記録の「更新済み」→吹き出し→消える、の段階を1本のタスクで進める。確認が置き換わった(idが変わった)・
            // 途中で取り消された(nilになった)時は、このタスクごとキャンセルされて古い段階を進めない。
            .task(id: rerecordConfirmation?.id) {
                guard rerecordConfirmation != nil else { return }
                do {
                    try await Task.sleep(for: Self.rerecordCalloutDelay)
                    rerecordConfirmation?.stage = .showingCallout
                    try await Task.sleep(for: Self.rerecordCalloutDuration)
                    withAnimation(.easeOut(duration: Self.rerecordDismissDuration)) {
                        rerecordConfirmation?.stage = .dismissing
                    }
                    try await Task.sleep(for: .seconds(Self.rerecordDismissDuration))
                    rerecordConfirmation = nil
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
                focusTask?.cancel()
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
                mapHeight = height
            }
    }

    private func mapLayer(prefecture: PrefectureExploration?, summary: ExplorationSummary) -> some View {
        // 長押しした場所の座標を得るためにMapReaderで包む(`handleMapLongPress`)。
        MapReader { proxy in
            // 区域を浮かせている間は地図を動かさない。上へのスワイプで地図までスクロールしてしまうのと、
            // 浮かせた形(浮かせた瞬間の画面の座標で持っている)が下の地図からずれるのを防ぐ。
            Map(
                position: $cameraPosition,
                interactionModes: areaLift.liftedArea == nil ? .all : [],
                selection: $selectedPlaceID
            ) {
                // ピースは地面に敷くものなので、ピンや現在地より先(下)に置く。
                MunicipalityPuzzleLayer(
                    municipalityPieces: puzzleStore.municipalityPieces,
                    municipalityPieceStrokes: puzzleStore.municipalityPieceStrokes,
                    municipalityMeshLines: puzzleStore.municipalityMeshLines,
                    showsMunicipalityMesh: puzzleStore.showsUnvisitedMunicipalities,
                    prefectureBorders: puzzleStore.prefectureBorders,
                    prefectureAreas: puzzleStore.prefectureAreas,
                    visitedCodes: visitedMunicipalityCodes,
                    designatedCityOutlines: puzzleStore.designatedCityOutlines,
                    designatedCities: designatedCityMapState,
                    frameLines: puzzleStore.frameLines,
                    completedPrefectureCodes: completedPrefectureCodes,
                    currentCode: viewModel.currentVisit?.municipality.code,
                    prefectureConquestLevels: prefectureConquestLevels,
                    emphasis: areaEffect.emphasis,
                    // 線の太さはカメラが止まったときだけ、ピースの入れ替えと同じ更新で変わる(`MunicipalityPuzzleStore.lineWidths`)。
                    lineWidths: puzzleStore.lineWidths
                )
                UserAnnotation()
                if showsPlacePins {
                    ForEach(savedPlaces) { place in
                        Marker(place.displayName, systemImage: "checkmark", coordinate: place.coordinate)
                            .tint(selectedPlaceID == place.persistentModelID ? .teal : .orange)
                            .tag(place.persistentModelID)
                    }
                }
                // Markerとは別に、再記録した場所の上に吹き出しを重ねる。Marker自体の見た目は変えない。
                // 選択用のtagを付けないので、地図の選択(selectedPlaceID)には関わらない。
                // 記録した直後の手応えなので、ピンを隠していても出す。
                if let confirmation = rerecordConfirmation, confirmation.stage != .updated,
                   let place = savedPlaces.first(where: { $0.persistentModelID == confirmation.placeID }) {
                    Annotation(coordinate: place.coordinate, anchor: .bottom) {
                        MapRerecordCallout(
                            placeName: confirmation.placeName,
                            isDismissing: confirmation.stage == .dismissing
                        )
                    } label: {
                        EmptyView()
                    }
                    .annotationTitles(.hidden)
                }
                // 地図を長押しした区域の名前。市区町村名を常に描くとAppleマップ標準の地名と二重に見えるため、
                // 知りたい所を長押ししたときだけ出す(`PressedAreaName`)。ピンより後(上)に置き、ピンに隠れないようにする。
                // 押している間は浮かせた区域と一緒に`MapLiftedAreaOverlay`が出し、ここは指を離した後だけ出す。
                if let pressedAreaName {
                    Annotation(coordinate: pressedAreaName.coordinate, anchor: .bottom) {
                        MapAreaNameCallout(name: pressedAreaName.name, isVisited: isAreaVisited(pressedAreaName.code))
                    } label: {
                        EmptyView()
                    }
                    .annotationTitles(.hidden)
                }
            }
            // タップはピンの選択に使うので、区域名は長押しで出す(`onTapGesture`だとピンを選べなくなる。`MapLongPressGesture`参照)。
            .gesture(MapLongPressGesture { event in
                handleMapLongPress(event, proxy: proxy)
            })
            // 浮かせた区域は地図と同じ大きさで重ねる(形を地図のビューの座標で持っているため)。
            .overlay {
                MapLiftedAreaOverlay(controller: areaLift)
            }
            // 長押しが効いたと指で分かるよう、区域を浮かせるたびに軽く震わせる。
            .sensoryFeedback(.impact(weight: .light), trigger: areaLift.liftedArea?.area) { _, newValue in newValue != nil }
            .mapStyle(transportLayer.mapStyle)
            .mapControls {
                MapCompass()
                MapScaleView()
            }
            // 動かしている最中に市区町村ポリゴンを読み込み直すと重くなるため、カメラが止まった時だけ表示範囲を伝える。
            .onMapCameraChange(frequency: .onEnd) { context in
                handleCameraSettled(at: context.region.center)
                visibleMapRect = context.rect
                MapRegionMemory.save(context.region)
                // ヘッダー・シートの裏にも地図は映っているので、ビュー全体を基準に読み込む(`MapFullFrameRect`参照)。
                let fullFrameRect = MapFullFrameRect.rect(
                    visibleRect: context.rect, mapHeight: mapHeight, topInset: headerOverlayHeight, bottomInset: mapBottomInset
                )
                let scale = BoundaryMapScale(visibleRect: context.rect, mapWidthPoints: mapWidth)
                // 区域へ寄せる移動がすぐ始まるなら、その移動が止まってから読み込む(`MapAreaFocusGate`)。
                if !areaFocusGate.deferIfPreparing(MKCoordinateRegion(fullFrameRect), scale: scale) {
                    puzzleStore.showRegion(MKCoordinateRegion(fullFrameRect), scale: scale)
                }
                areaEffect.cameraDidSettle(visibleRect: context.rect)
                if let scale {
                    switchToMunicipalityPageIfZoomedIn(scale: scale)
                }
            }
            // 地図を動かしている間は脈打ちを止める。操作中は毎フレーム呼ばれるため、ここでは脈打ち中かを見るだけにし、
            // 止めるときの1回しか状態を書き換えない(書き換えるたびに画面全体が描き直されるため)。
            .onMapCameraChange(frequency: .continuous) { _ in
                if areaEffect.isPulsing {
                    areaEffect.stopPulse()
                }
            }
            .onChange(of: loadingBoundaryMode, initial: true) { _, mode in
                puzzleStore.setDisplayMode(mode)
            }
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { width in
                mapWidth = width
                areaEffect.updateMapWidth(width)
            }
            // シートに隠れる分をセーフエリアから除き、法的表示とカメラの中心をシートの上に収める。
            .safeAreaPadding(.bottom, mapBottomInset)
            // MapKit標準のコンパス/スケールはセーフエリアを避けて自動配置されるため、
            // ヘッダーの実測高さ分だけ上のセーフエリアも広げて、両者が重ならないようにする。
            .safeAreaPadding(.top, headerOverlayHeight)
            .overlay(alignment: .top) {
                // safeAreaInsetだとカメラの表示枠まで縮むため、overlayで地図の上に重ねるだけにする。
                VStack(alignment: .trailing, spacing: 4) {
                    MapProgressHeader(
                        prefecture: prefecture,
                        summary: summary,
                        prefectureMap: prefecture.flatMap { silhouetteStore.prefectureMaps[$0.code] },
                        japanMap: silhouetteStore.japanMap,
                        page: progressPageBinding,
                        showPrefecture: showPrefectureProgress,
                        showNationwide: showNationwideProgress
                    )
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let currentLocationName {
                        MapCurrentLocationBadge(
                            name: currentLocationName, isRecorded: isCurrentPlaceVisited, onTap: handleCurrentLocationBadgeTap
                        )
                        .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 2)
                .padding(.bottom, 8)
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.height
                } action: { height in
                    headerOverlayHeight = height
                }
            }
            .overlay(alignment: .bottomTrailing) {
                VStack(spacing: 12) {
                    Button("現在地へ戻る", systemImage: "location.fill") {
                        selectedPlaceID = nil
                        refreshLocation()
                    }
                    .labelStyle(.iconOnly)
                    .font(.title2)
                    .frame(width: 56, height: 56)
                    .contentShape(Circle())
                    .glassEffect(.regular, in: Circle())
                    .disabled(viewModel.isBusy)

                    MapTransportLayerButton(layer: $transportLayer)

                    MapPinVisibilityButton(showsPins: $showsPlacePins)
                }
                .padding(.trailing, 16)
                .padding(.bottom, mapBottomInset + 16)
            }
        }
    }

    /// 区域名の吹き出しを出しておく長さ。名前を読むには足り、地図を見る邪魔にならない程度。
    private static let pressedAreaNameDuration: Duration = .seconds(3)

    /// 地図の長押しの各段階を受け取る。
    /// - 長押しが成立したら、その場所の区域(市区町村ページなら市区町村、全国ページなら都道府県)を名前と一緒に浮かせる。
    ///   市区町村ページでは見ている縮尺の単位から始め(`AreaPressLevels`)、押し続ければ一段ずつ指の下の区域へ降りる
    ///   (都道府県 → 政令指定都市・東京23区 → 区・市区町村、1.8.0 (31))。
    ///   区域の外(海など)を長押ししたら、出ている吹き出しを消すだけにする。
    /// - 浮かせたまま上へスワイプして指を離したら、その区域の詳細を開く。ピンを出していなくても区域から詳細へ行けるようにするため。
    /// - 上へ払わずに離したら、これまでどおり名前の吹き出しを少しの間だけ残す。
    private func handleMapLongPress(_ event: MapLongPressGesture.Event, proxy: MapProxy) {
        switch event {
        case .began(let position):
            liftArea(at: position, proxy: proxy)
        case .moved(let translation):
            areaLift.move(by: translation)
            // 動かし始めたら上へ払う操作とみなし、下の段への切り替えはやめる(払っている最中に形が変わらないように)。
            if !DesignatedCityPressPolicy.isHoldingStill(translation) {
                areaNarrowingTask?.cancel()
            }
        case .ended(let translation):
            areaNarrowingTask?.cancel()
            recordHiddenGesture()
            // 詳細を開くときは地図をその区域へ寄せるので、形は戻さずにその場で消す。
            let opensDetail = MapAreaLiftSwipe.opensDetail(after: translation)
            guard let liftedArea = dropLiftedArea(returnsToPlace: !opensDetail) else { return }
            if opensDetail {
                openDetail(of: liftedArea)
            } else {
                showPressedAreaName(liftedArea.area)
            }
        case .cancelled:
            areaNarrowingTask?.cancel()
            recordHiddenGesture()
            dropLiftedArea(returnsToPlace: true)
        }
    }

    /// 今の長押しでどこまで降りたかを、かくし技、みっけ！の段に反映する。押している最中に知らせが出て
    /// 邪魔をしないよう、指を離したときにまとめて反映する。段は下げない。
    private func recordHiddenGesture() {
        let level = HiddenGestureProgress.level(reaching: currentPressLiftedKinds)
        currentPressLiftedKinds = []
        if level > hiddenGestureLevel {
            hiddenGestureLevel = level
        }
    }

    private func liftArea(at position: CGPoint, proxy: MapProxy) {
        pressedAreaNameHideTask?.cancel()
        areaNarrowingTask?.cancel()
        pressedAreaName = nil
        currentPressLiftedKinds = []
        guard let coordinate = proxy.convert(position, from: .local),
              let boundary = puzzleStore.area(at: coordinate) else { return }
        guard progressPage == .municipalities else {
            lift(boundary, as: .prefecture, at: coordinate, position: position, proxy: proxy)
            return
        }
        let levels = pressedAreaLevels(of: boundary)
        guard let first = levels.first else { return }
        lift(first.boundary, as: first.kind, at: coordinate, position: position, proxy: proxy)
        stepDownWhileHolding(through: levels, at: coordinate, position: position, proxy: proxy)
    }

    /// 市区町村ページで長押しした区域`boundary`から、浮かせる段を浮かせる順に並べる(`AreaPressLevels`、1.8.0 (31))。
    /// 県の形を読み込んでいない(県から始める縮尺の手前で地図が止まった)ときは県を飛ばす。最後は必ず`boundary`そのもの。
    private func pressedAreaLevels(of boundary: AdministrativeBoundary) -> [(boundary: AdministrativeBoundary, kind: LiftedArea.Kind)] {
        let city = puzzleStore.designatedCity(ofWard: boundary)
        let cityFitsOnScreen = city.flatMap { city in
            visibleMapRect.map { visibleRect in
                DesignatedCityPressPolicy.selectsWholeCity(
                    cityRect: DesignatedCityPressPolicy.mapRect(of: city.polygons), visibleRect: visibleRect
                )
            }
        } ?? false
        let visibleWidthMeters = visibleMapRect.flatMap {
            BoundaryMapScale(visibleRect: $0, mapWidthPoints: mapWidth)?.visibleWidthMeters
        }
        let kinds = AreaPressLevels.levels(
            visibleWidthMeters: visibleWidthMeters, isInCity: city != nil, cityFitsOnScreen: cityFitsOnScreen
        )
        return kinds.compactMap { kind in
            switch kind {
            case .prefecture: puzzleStore.prefecture(code: boundary.prefectureCode).map { ($0, kind) }
            case .designatedCity: city.map { ($0, kind) }
            case .municipality: (boundary, kind)
            }
        }
    }

    private func lift(
        _ boundary: AdministrativeBoundary, as kind: LiftedArea.Kind,
        at coordinate: CLLocationCoordinate2D, position: CGPoint, proxy: MapProxy
    ) {
        areaLift.lift(liftedArea(of: boundary, as: kind, at: coordinate, position: position, proxy: proxy))
        currentPressLiftedKinds.append(kind)
    }

    private func liftedArea(
        of boundary: AdministrativeBoundary, as kind: LiftedArea.Kind,
        at coordinate: CLLocationCoordinate2D, position: CGPoint, proxy: MapProxy
    ) -> LiftedArea {
        // 浮かせている間は地図を止めるので、形は浮かせた瞬間に一度だけ画面の座標へ写せばよい。
        // 東京都は遠い島を除いた本土だけにする(`LiftedAreaIslands`)。
        let polygons = LiftedAreaIslands.polygonsToLift(of: boundary, as: kind, pressedAt: coordinate)
        let outline = LiftedAreaOutline.path(for: polygons) { proxy.convert($0, to: .local) }
        return LiftedArea(
            area: PressedAreaName(code: boundary.code, name: boundary.name, coordinate: coordinate),
            kind: kind,
            isVisited: isAreaVisited(boundary.code),
            outline: outline,
            tone: liftedAreaTone(code: boundary.code, as: kind),
            pressLocation: position,
            visibleArea: unobscuredMapArea(proxy: proxy)
        )
    }

    /// 浮かせる区域の、地図での塗り分け(1.8.0 (32))。浮かせた形を地図と同じ色で描くのに使う(`LiftedAreaLook`)。
    /// 都道府県はどちらのページで浮かせても制覇率の段階の色にする。
    private func liftedAreaTone(code: String, as kind: LiftedArea.Kind) -> LiftedAreaTone {
        switch kind {
        case .prefecture:
            let prefecture = summary.prefectures.first { $0.code == code }
            return .prefecture(prefecture.map(PrefectureConquestLevel.init) ?? .unvisited)
        case .designatedCity:
            return .city(
                isTokyoSpecialWards: code == TokyoSpecialWards.key,
                isCompleted: designatedCity(key: code)?.isComplete ?? false
            )
        case .municipality:
            // 地図で外周の中を薄い青で塗っている(区を1つでも訪れた)政令指定都市の区。
            let visitedCityWardCodes = Set(
                summary.designatedCities.filter(\.isVisited).flatMap { $0.wards.map(\.code) }
            )
            return LiftedAreaTone.municipality(
                code: code, visitedCodes: visitedMunicipalityCodes, visitedCityWardCodes: visitedCityWardCodes
            )
        }
    }

    /// ヘッダーやシート・フッターに隠れていない地図の範囲(地図のビューの座標)。浮かせた形はこの中央へ運ぶ。
    /// カメラの表示範囲(`visibleMapRect`、セーフエリアを除いた範囲)の角を画面へ写して求める。
    /// 区域の形と同じ`MapProxy`で写すので、地図がステータスバーの裏まで広がっていても座標がずれない。
    private func unobscuredMapArea(proxy: MapProxy) -> CGRect {
        guard let visibleMapRect,
              let topLeft = proxy.convert(MKMapPoint(x: visibleMapRect.minX, y: visibleMapRect.minY).coordinate, to: .local),
              let bottomRight = proxy.convert(MKMapPoint(x: visibleMapRect.maxX, y: visibleMapRect.maxY).coordinate, to: .local)
        else {
            // 地図が一度も止まっていない(表示範囲がまだ無い)ときは、地図の高さとヘッダー・下の余白から見積もる。
            return CGRect(
                x: 0, y: headerOverlayHeight,
                width: mapWidth, height: max(0, mapHeight - headerOverlayHeight - mapBottomInset)
            )
        }
        return CGRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
    }

    /// 浮かせたあと、指を動かさずに押し続けたら、`DesignatedCityPressPolicy.narrowingDelay`ごとに一段ずつ下の段
    /// (`levels`の次)へ切り替える。引いたままでも区・市区町村を選べるようにするため。切り替わるたびに触覚が起き、
    /// 上の段の形が下の段へ向かって大きくなりながら中の境が浮かび、下の段だけが残る(`LiftedAreaNarrowing`、1.8.0 (30))。
    /// 動きを減らす設定では下の段をそのまま浮かせる。
    private func stepDownWhileHolding(
        through levels: [(boundary: AdministrativeBoundary, kind: LiftedArea.Kind)],
        at coordinate: CLLocationCoordinate2D, position: CGPoint, proxy: MapProxy
    ) {
        guard levels.count > 1 else { return }
        areaNarrowingTask = Task {
            for (upper, lower) in zip(levels, levels.dropFirst()) {
                try? await Task.sleep(for: DesignatedCityPressPolicy.narrowingDelay)
                // 離した・払い始めた・別の場所を押し直したら、そこで止める。
                guard !Task.isCancelled, areaLift.liftedArea?.area.code == upper.boundary.code,
                      DesignatedCityPressPolicy.isHoldingStill(areaLift.translation) else { return }
                // 下の段も、浮かせた形はいつもの大きさで見せる(`LiftedAreaPlacement.displaySide`)。
                let lowerArea = liftedArea(of: lower.boundary, as: lower.kind, at: coordinate, position: position, proxy: proxy)
                if reduceMotion {
                    areaLift.lift(lowerArea)
                } else {
                    let innerLines = LiftedAreaOutline.path(for: innerPolygons(of: upper, at: coordinate)) {
                        proxy.convert($0, to: .local)
                    }
                    areaLift.narrow(to: lowerArea, wardLines: innerLines)
                }
                currentPressLiftedKinds.append(lower.kind)
            }
        }
    }

    /// 上の段の区域の中の境(下の段へ切り替える演出で浮かび上がらせる線)。県なら県の中の市区町村、市(23区)なら区。
    /// 浮かせた県が東京都の本土だけのときは、離れた島の町村の線は描かない(本土の形の外に線が浮かないように)。
    private func innerPolygons(
        of upper: (boundary: AdministrativeBoundary, kind: LiftedArea.Kind), at coordinate: CLLocationCoordinate2D
    ) -> [BoundaryPolygon] {
        switch upper.kind {
        case .prefecture:
            let liftedBoxes = LiftedAreaIslands.polygonsToLift(of: upper.boundary, as: .prefecture, pressedAt: coordinate)
                .map(\.boundingBox)
            return puzzleStore.municipalities(inPrefecture: upper.boundary.code)
                .flatMap(\.polygons)
                .filter { polygon in liftedBoxes.contains { $0.intersects(polygon.boundingBox) } }
        case .designatedCity:
            guard let ward = puzzleStore.area(at: coordinate) else { return [] }
            return puzzleStore.wards(inSameCityAs: ward).flatMap(\.polygons)
        case .municipality:
            return []
        }
    }

    @discardableResult
    private func dropLiftedArea(returnsToPlace: Bool) -> LiftedArea? {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            areaLift.drop(returnsToPlace: returnsToPlace)
        }
    }

    /// 指を離した後、区域名の吹き出しを少しの間だけ出す。ピンを選んだら`handleSelectionChange`で消す。
    private func showPressedAreaName(_ areaName: PressedAreaName) {
        pressedAreaNameHideTask?.cancel()
        pressedAreaName = areaName
        pressedAreaNameHideTask = Task {
            try? await Task.sleep(for: Self.pressedAreaNameDuration)
            // 取り消し(次の長押し)なら、新しい吹き出しを消さないようここで止める。
            guard !Task.isCancelled else { return }
            pressedAreaName = nil
        }
    }

    /// 浮かせた区域の詳細を、ピンを選んだときと同じ中段のシートで開き、ピンと同じくその区域全体へ地図を寄せる。
    /// 市区町村なら市区町村の詳細、政令指定都市なら市の詳細(区の一覧)、都道府県ならその県の市区町村の一覧を開く。
    /// 東京23区まるごとは、23区の制覇率のページを開く(1.8.0 (32)。「戻る」で東京都の一覧へ行けるよう、県 → 東京23区と積む)。
    /// 政令指定都市の区の詳細は「戻る」で市の詳細へ行けるよう、県 → 市 → 区の順に積む。23区の区も県 → 東京23区 → 区。
    private func openDetail(of liftedArea: LiftedArea) {
        let area = liftedArea.area
        // 寄せる処理は市区町村を受け取る。県へ寄せるときに使うのは都道府県コードだけなので、その県の行を渡す。
        let focusMunicipality: Municipality?
        let focusPage: MapProgressPage
        let routes: [MapSheetRoute]
        switch liftedArea.kind {
        case .municipality:
            guard let municipality = municipalities.first(where: { $0.code == area.code }) else { return }
            var municipalityRoutes = municipalityDetailRoutes(municipality)
            if let city = designatedCity(containingWard: municipality.code) {
                municipalityRoutes.insert(.designatedCityDetail(code: city.code), at: 1)
            } else if TokyoSpecialWards.contains(code: municipality.code) {
                municipalityRoutes.insert(.tokyoSpecialWards, at: 1)
            }
            routes = municipalityRoutes
            focusMunicipality = municipality
            focusPage = .municipalities
        case .designatedCity:
            guard let city = designatedCity(key: area.code) else { return }
            let prefectureName = summary.prefectures.first { $0.code == city.prefectureCode }?.name ?? ""
            if city.code == TokyoSpecialWards.key {
                routes = [.prefecture(code: city.prefectureCode, name: prefectureName), .tokyoSpecialWards]
            } else {
                routes = [.prefecture(code: city.prefectureCode, name: prefectureName), .designatedCityDetail(code: city.code)]
            }
            // 市まるごとは画面に収まるくらい引いているときだけ浮かぶので、地図は動かさない。
            focusMunicipality = nil
            focusPage = .municipalities
        case .prefecture:
            let name = summary.prefectures.first { $0.code == area.code }?.name ?? area.name
            routes = [.prefecture(code: area.code, name: name)]
            focusMunicipality = municipalities.first { $0.prefectureCode == area.code }
            focusPage = .prefectures
        }
        selectedPlaceID = nil
        sheetPath = routes
        presentSheet(at: .medium)
        // ピンを選んだときと同じく、その区域全体へ寄せる。
        if let focusMunicipality {
            requestAreaFocus(on: focusMunicipality, at: area.coordinate, zoomingTo: focusPage)
        }
    }

    /// 区が属する政令指定都市の訪問状況。政令指定都市の区でなければ(東京23区の区も)nil。
    /// 23区は都道府県のページの分類で、23区そのものの詳細を持たないため(1.8.0 (31))。
    private func designatedCity(containingWard code: String) -> DesignatedCityExploration? {
        summary.prefectures.lazy.flatMap(\.designatedCities).first { city in city.wards.contains { $0.code == code } }
    }

    /// 地図の形のキー(`DesignatedCity.key`)から、政令指定都市の訪問状況を探す。
    /// `TokyoSpecialWards.key`なら23区まるごと(浮かせた23区が訪問済みか・東京都のページを開くのに使う)を返す。
    private func designatedCity(key: String) -> DesignatedCityExploration? {
        if key == TokyoSpecialWards.key { return summary.tokyoSpecialWards }
        return summary.prefectures.lazy.flatMap(\.designatedCities).first {
            DesignatedCity.key(prefectureCode: $0.prefectureCode, cityName: $0.name) == key
        }
    }

    /// 吹き出しの区域が記録済みか。全国ページでは都道府県の制覇率の段階で、市区町村ページでは記録の有無で判断する。
    /// 市区町村ページで浮かせた都道府県(1.8.0 (31)。コードは2桁で、市区町村の5桁と見分けられる)は、県の訪問で判断する。
    private func isAreaVisited(_ code: String) -> Bool {
        // 政令指定都市まるごと(キーは「23/名古屋市」の形)は、区を1つでも訪れていれば訪問済み。
        if let city = designatedCity(key: code) {
            return city.isVisited
        }
        if let prefectureConquestLevels {
            return (prefectureConquestLevels[code] ?? .unvisited) != .unvisited
        }
        if code.count == 2, let prefecture = summary.prefectures.first(where: { $0.code == code }) {
            return prefecture.isVisited
        }
        return visitedMunicipalityCodes.contains(code)
    }

    private func handleSelectionChange() {
        if let selectedPlace {
            pressedAreaNameHideTask?.cancel()
            pressedAreaName = nil
            // ピンを選ぶと地図がそのピンへ動いて再記録の場所から離れるため、吹き出しは待たずに消す。
            rerecordConfirmation = nil
            // ピンの地点だけでなく、その区域(都道府県の表示なら都道府県)全体が収まる縮尺で見せる。
            if let municipality = selectedPlace.municipality {
                requestAreaFocus(on: municipality, at: selectedPlace.coordinate)
            } else {
                focusTask?.cancel()
                focusMap(on: selectedPlace.coordinate)
            }
            // 展開済みかどうかに関わらず、ここでpathを確定させる(展開側では計算し直さない)。
            sheetPath = expandedRoutes(for: selectedPlace)
            presentSheet(at: .medium)
        } else if isSheetExpanded, sheetPath.contains(where: \.isPlaceDetail) {
            // ピン以外の場所をタップして選択が外れたら、シートを閉じてフッターへ戻す。
            // 長押しした区域・現在地バッジの詳細を開くときも選択を外すが、そのときはpathが先にその詳細へ
            // 置き換わっているので閉じない(閉じると開いたばかりのシートが消える)。
            isSheetExpanded = false
        }
    }

    /// ヘッダー下の現在地バッジをタップしたら、選択中のピンを解除して現在地自身の詳細を見せる。
    private func handleCurrentLocationBadgeTap() {
        guard let municipality = viewModel.currentVisit?.municipality else { return }
        showMunicipalityDetail(municipality, detent: .medium)
        requestCurrentAreaFocus(municipality)
    }

    /// 起動直後の現在地は、ヘッダーのページによらず市区町村ページで寄せる縮尺(市区町村全体が収まる範囲)で見せる。
    /// 座標が分かった時点の`focusMap(on:)`は住所の確認を待たないための仮の寄せ方で、市区町村が分かったらここで寄せ直す。
    /// 待つ間にユーザーが地図を動かした・ピンを選んだ場合は、その操作を優先して寄せ直さない。
    private func focusLaunchMapOnCurrentMunicipality() {
        guard !cameraPosition.positionedByUser, selectedPlaceID == nil,
              let municipality = viewModel.currentVisit?.municipality,
              let location = viewModel.currentLocation
        else { return }
        requestAreaFocus(on: municipality, at: location.coordinate, zoomingTo: .municipalities)
    }

    private func requestCurrentAreaFocus(_ municipality: Municipality) {
        guard let location = viewModel.currentLocation else { return }
        requestAreaFocus(on: municipality, at: location.coordinate)
    }

    /// 区域全体の範囲を(まだ無ければ)読み込んでから、その区域へ地図を寄せる。
    /// `zoomPage`は寄せる単位。省略時は表示中のページに合わせる(起動直後だけ市区町村を指定する)。
    /// 読み込みを待つ間に表示の切り替えやピンの選択が変わったら、古い依頼なので寄せない。
    private func requestAreaFocus(
        on municipality: Municipality, at coordinate: CLLocationCoordinate2D, zoomingTo zoomPage: MapProgressPage? = nil
    ) {
        focusTask?.cancel()
        let requestedPage = progressPage
        let focusPage = zoomPage ?? requestedPage
        let requestedSelection = selectedPlaceID
        let gateRequest = areaFocusGate.beginPreparing()
        focusTask = Task {
            switch focusPage {
            case .municipalities:
                await puzzleStore.prepareFocusRect(forMunicipality: municipality.code, prefectureCode: municipality.prefectureCode)
            case .prefectures:
                await puzzleStore.prepareFocusRect(forPrefecture: municipality.prefectureCode)
            }
            guard !Task.isCancelled, requestedPage == progressPage, requestedSelection == selectedPlaceID else {
                // 寄せないなら、準備中に止まった範囲でピースを読み込む(古い範囲のまま残さない)。
                showPuzzleRegion(areaFocusGate.finishPreparing(gateRequest, didMoveCamera: false))
                return
            }
            let arrival = focusMap(onAreaOf: municipality, at: coordinate, page: focusPage)
            _ = areaFocusGate.finishPreparing(gateRequest, didMoveCamera: true)
            // すでにその範囲を表示していてカメラが動かなければ、止まった通知が来ない。移動が終わるころに、
            // 通知が来なかった分だけ準備中に止まった範囲で読み込む(取り消されたときもここで読み込む)。
            try? await Task.sleep(until: arrival + Self.areaFocusSettleGrace)
            showPuzzleRegion(areaFocusGate.takePending())
        }
    }

    /// 寄せる移動が終わってから、止まった通知を待つ余裕。
    private static let areaFocusSettleGrace: Duration = .milliseconds(300)

    /// `MapAreaFocusGate`が預かっていた範囲でピースを読み込む。nilなら何もしない。
    private func showPuzzleRegion(_ pending: MapAreaFocusGate.PendingRegion?) {
        guard let pending else { return }
        puzzleStore.showRegion(pending.region, scale: pending.scale)
    }

    /// ヘッダーの市区町村ページをタップしたら、表示中の都道府県の市区町村踏破率を開く。
    /// 旅の記録(都道府県一覧)の階層に積むので、シート内の戻る操作でそのまま旅の記録まで遡れる。
    ///
    /// `showMunicipalityDetail`と違い、ピンの選択は解除しない。ヘッダーの都道府県は選択中のピンに
    /// 追従しているため、解除するとヘッダーだけ現在地の都道府県に戻って開いた一覧と食い違ううえ、
    /// 選択解除を受けた`handleSelectionChange`が展開中のシートを折りたたんでしまうため。
    /// 選択はシートを折りたたんだ時に`handleExpansionChange`で解除される。
    private func showPrefectureProgress(_ prefecture: PrefectureExploration) {
        sheetPath = [.prefecture(code: prefecture.code, name: prefecture.name)]
        presentSheet(at: .large)
    }

    /// ヘッダーの全国ページをタップしたら、旅の記録(都道府県の踏破率)そのものを開く。
    /// ピンの選択を解除しない理由は`showPrefectureProgress`と同じ。
    private func showNationwideProgress() {
        sheetPath = []
        presentSheet(at: .large)
    }

    /// 市区町村詳細を、都道府県一覧(旅の記録)のナビゲーション階層に乗せて開く。現在地バッジ・
    /// 記録儀式シートの「みどころを見る」など、どこから開いても同じ階層(詳細→都道府県一覧→
    /// 旅の記録)に合流させ、その階層をそのまま遡って戻れるようにする(孤立した画面にしない)。
    private func showMunicipalityDetail(_ municipality: Municipality, detent: PresentationDetent) {
        selectedPlaceID = nil
        sheetPath = municipalityDetailRoutes(municipality)
        presentSheet(at: detent)
    }

    /// 儀式・誘いのシートの「みどころを見る」。そのシートを閉じるアニメーションの最中に旅の記録のシートを
    /// 出すと提示が重なって無視されるため、一呼吸置いてから開く。pathは先に積む。お祝いシートの
    /// onDismissが「みどころへ進んだか」をpathで判定するため、閉じる前に確定させておく必要がある。
    private func showMunicipalityDetailAfterCeremony(_ municipality: Municipality) {
        selectedPlaceID = nil
        sheetPath = municipalityDetailRoutes(municipality)
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            presentSheet(at: .large)
        }
    }

    private func municipalityDetailRoutes(_ municipality: Municipality) -> [MapSheetRoute] {
        [
            .prefecture(code: municipality.prefectureCode, name: municipality.prefectureName),
            .currentMunicipalityDetail(municipality),
        ]
    }

    /// 旅の記録のシートを指定の高さで開く。既に開いていれば高さだけ変える。
    /// pathは呼び出し側が先に確定させること(高さの候補`sheetDetents`がpathで決まるため)。
    private func presentSheet(at detent: PresentationDetent) {
        sheetDetent = detent
        isSheetExpanded = true
    }

    /// pathは常に呼び出し側(ピン選択・現在地バッジ・旅の記録リンク)が展開前に確定させるので、
    /// ここでは折りたたんだ時の後片付けだけ行う。
    private func handleExpansionChange(_ isExpanded: Bool) {
        guard !isExpanded else {
            // 広げると再記録ボタンが隠れ、「更新済み」の続きを見届けられないため、吹き出しごと待たずに消す。
            rerecordConfirmation = nil
            return
        }
        sheetPath = []
        selectedPlaceID = nil
        // ピン選択中・旅の記録展開中(「みどころを見る」からの遷移含む)は儀式シートの表示を
        // 見送っているため、フッターに戻った直後に改めて提示し直す。誘いシートを記録の
        // 唯一の入口にするには、見送った分をここで必ず回収する必要がある。
        handlePrefectureVisitChange()
        handleMunicipalityVisitChange()
    }

    /// 下へスワイプして閉じると`isSheetExpanded`がfalseになり、`handleExpansionChange`で後片付けする。
    private func sheetContent() -> some View {
        expandedSheetContent
            .presentationDetents(sheetDetents, selection: $sheetDetent)
            // iOS 26のシートは途中の高さだとガラスになり、白いカードの後ろが透けて灰色っぽく見えるため、白で塗る。
            .presentationBackground(Pop.paper)
            .presentationBackgroundInteraction(backgroundInteraction)
            .presentationDragIndicator(.visible)
    }

    private var expandedSheetContent: some View {
        NavigationStack(path: $sheetPath) {
            SavedPlacesScreen(summary: summary)
                .navigationDestination(for: MapSheetRoute.self) { route in
                    switch route {
                    case .prefecture(let code, let name):
                        PrefectureExplorationScreen(prefectureCode: code, name: name)
                    case .tokyoSpecialWards:
                        TokyoSpecialWardsExplorationScreen()
                    case .municipalityDetail(let place):
                        MunicipalityDetailScreen(municipality: place.municipality, fallbackName: place.address)
                    case .currentMunicipalityDetail(let municipality):
                        MunicipalityDetailScreen(municipality: municipality, fallbackName: municipality.municipalityName)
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
        .environment(silhouetteStore)
        .environment(badgeStore)
        .environment(\.showBadgeAreaOnMap, showBadgeArea)
        .environment(\.badgeCurrentPrefectureCode, viewModel.currentVisit?.municipality.prefectureCode)
    }

    private var footer: some View {
        MapCurrentPlaceCard(
            // 記録中・更新済みの間は、currentVisitの差し替えや@Queryへの反映のタイミングに左右されず
            // ボタン自体を残し、押したボタンの状態遷移を最後まで見届けられるようにする。
            isVisited: isCurrentPlaceVisited || rerecordButtonPhase != .idle,
            statusText: viewModel.statusText,
            errorMessage: viewModel.errorMessage,
            recordButtonPhase: rerecordButtonPhase,
            latestPlace: savedPlaces.first,
            save: handleRerecordTap,
            refresh: refreshLocation,
            showRecords: {
                sheetPath = []
                presentSheet(at: .large)
            },
            showSettings: { isSettingsPresented = true }
        )
        .padding(.horizontal, 16)
        .padding(.bottom, Self.footerBottomPadding)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.height
        } action: { height in
            footerHeight = height
        }
        // 儀式・誘い・設定のシートは、フッターを出している間(「日本」の儀式の後)にしか出ないため、フッターに付ける。
        // 旅の記録のシートを開いている間は出さない(`handlePrefectureVisitChange`などの判定)ので、提示が重ならない。
        .sheet(isPresented: $isSettingsPresented, onDismiss: {
            // 設定を開いている間は儀式・誘いのシートの表示を見送っているため、閉じた直後に改めて提示し直す
            // (シートを折りたたんだ時の`handleExpansionChange`と同じ回収)。
            handlePrefectureVisitChange()
            handleMunicipalityVisitChange()
        }) {
            SettingsScreen()
        }
        .sheet(isPresented: $isPrefectureIntroPresented) {
            PrefectureFirstVisitSheet(
                prefectureName: viewModel.currentVisit?.municipality.prefectureName ?? "",
                confirm: confirmPrefectureVisit
            )
            .measuredSheetHeight($prefectureIntroHeight)
            .presentationBackground(Pop.paper)
            // ボタン(confirm)以外では閉じられないようにする。ドラッグで動かせる見た目も紛らわしいので消す。
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $isMunicipalityInvitationPresented) {
            // measuredSheetHeightは`if let`などの分岐の内側ではなく、必ずシート内容の最上位(Group)に
            // 付ける。分岐の内側に付けると、初回の高さは反映されるが画像が届いた後の高さ更新が
            // 提示側に伝わらず、ボタンが見切れたままになる(定義箇所のコメント参照)。
            Group {
                if let municipality = viewModel.currentVisit?.municipality {
                    MunicipalityFirstVisitSheet(
                        mode: .invitation(municipality: municipality, save: {
                            isMunicipalityInvitationPresented = false
                            handleSaveTap()
                        }),
                        dismiss: { isMunicipalityInvitationPresented = false },
                        showDetail: {
                            isMunicipalityInvitationPresented = false
                            showMunicipalityDetailAfterCeremony(municipality)
                        }
                    )
                }
            }
            .measuredSheetHeight($municipalityInvitationHeight)
            .presentationBackground(Pop.paper)
            // 記録する/みどころを見る、以外では閉じられないようにする。この誘いシートが
            // 未訪問の場所を記録する唯一の入口なので、スワイプで取りこぼせないようにする。
            .interactiveDismissDisabled()
        }
        .sheet(isPresented: $isMunicipalityCelebrationPresented, onDismiss: {
            // 「みどころを見る」で詳細へ進んだ場合(sheetPathが積まれている)は、読んでいる最中に割り込まない。
            // その場合の案内は次の初訪問のお祝いの後に回る。
            if sheetPath.isEmpty {
                onFirstVisitCelebrationFinished(savedPlaces.lazy.filter { $0.municipality != nil }.count)
            }
        }) {
            // 誘いシートと同じ理由で、measuredSheetHeightは`if let`の外(Group)に付ける。
            Group {
                if let result = viewModel.result {
                    MunicipalityFirstVisitSheet(
                        mode: .celebration(
                            result: result,
                            municipality: viewModel.currentVisit?.municipality,
                            designatedCity: result.firstDesignatedCityCode.flatMap { code in
                                municipalities.first { $0.code == code }
                            }
                        ),
                        dismiss: { isMunicipalityCelebrationPresented = false },
                        showDetail: {
                            isMunicipalityCelebrationPresented = false
                            if let municipality = viewModel.currentVisit?.municipality {
                                showMunicipalityDetailAfterCeremony(municipality)
                            }
                        }
                    )
                }
            }
            .measuredSheetHeight($municipalityCelebrationHeight)
            .presentationBackground(Pop.paper)
        }
    }

    /// municipalities/savedPlaces/visitedPrefecturesのいずれかが変わった時だけsummaryを計算し直すための
    /// まとめたトリガー値。onChangeを3つ並べると型検査が重くなりすぎるため1つにまとめている。
    ///
    /// 最後の記録の時刻も含める。再訪で記録し直すと件数は変わらないが記録した場所が変わり、距離で判定するバッジ
    /// (超・境目！)の結果が変わりうるため。記録し直すのはボタン操作の時だけなので、集計し直しても重くならない。
    private var summaryInputCounts: [Int] {
        [
            municipalities.count, savedPlaces.count, visitedPrefectures.count,
            Int(savedPlaces.first?.savedAt.timeIntervalSince1970 ?? 0),
        ]
    }

    private func refreshSummary() {
        summary = ExplorationProgressCalculator().summarize(
            models: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures
        )
        designatedCityMapState = DesignatedCityMapState(summary.designatedCities)
        shareMilestoneStore.update(summary: summary)
        refreshBadges()
    }

    /// バッジを評価し直す。訪問記録の集計が変わったときと、シェアし終えた回数・長押しの操作の段が変わったときに呼ぶ。
    private func refreshBadges() {
        badgeStore.update(
            summary: summary,
            visitPoints: savedPlaces.compactMap { place in
                place.municipality.map {
                    BadgeVisitPoint(code: $0.code, latitude: place.latitude, longitude: place.longitude, recordedAt: place.savedAt)
                }
            },
            completedShareCount: completedShareCount,
            hiddenGestureLevel: HiddenGestureProgress.effectiveLevel(
                storedLevel: hiddenGestureLevel, legacyDetailOpenCount: legacyLongPressDetailOpenCount
            )
        )
    }

    /// 出せる状態になったら、少し落ち着くのを待ってからバッジ獲得の知らせを出す。
    /// 待つのは、儀式シートを閉じた直後や、保存から地図の演出・儀式シートへ移る隙間に割り込まないため。
    /// 待っている間に状態が変われば(`BadgeAnnouncementTrigger`が変わる)このタスクごと取り消される。
    private func presentBadgeAnnouncementWhenCalm() async {
        guard canPresentBadgeAnnouncement, let pending = badgeStore.pendingAnnouncement else { return }
        do {
            try await Task.sleep(for: .milliseconds(800))
        } catch {
            // 取り消し(状態の変化)だけが投げられる。変化後の状態で走り直すタスクに任せる。
            return
        }
        // 見せ始めた時点で済んだことにし、アプリを閉じても同じ知らせを繰り返さない。
        badgeStore.markAnnounced(pending)
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) {
            badgeAnnouncement = pending
        }
    }

    private func dismissBadgeAnnouncement() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
            badgeAnnouncement = nil
        }
    }

    /// 知らせの「シェアする」。知らせを閉じてから、そのバッジのシェア画面を開く。
    private func shareBadgeFromAnnouncement(_ id: BadgeID) {
        badgeAnnouncement = nil
        sharingBadge = BadgeShareRequest(id: id)
    }

    /// 知らせの「詳しく見る」。1種類ならその詳細を、まとめての知らせならバッジ図鑑を、旅の記録のシートで開く。
    /// どちらも旅の記録 → バッジ図鑑の階層に積み、戻る操作でそのまま図鑑・旅の記録まで遡れるようにする。
    private func showBadgesFromAnnouncement() {
        guard let announcement = badgeAnnouncement else { return }
        badgeAnnouncement = nil
        var routes: [MapSheetRoute] = [.badgeCollection]
        if case .newlyEarned(let unlocks) = announcement, unlocks.count == 1, let unlock = unlocks.first {
            routes.append(.badge(unlock.id))
        }
        sheetPath = routes
        presentSheet(at: .large)
    }

    /// バッジの詳細の「地図で探す」。旅の記録のシートを閉じ、対象の地域へ地図を寄せる。
    /// 独自の地図機能は作らず、ふだんの地図(訪問済みの塗り分け)の上で未訪問の区域を探してもらう。
    private func showBadgeArea(_ focus: BadgeMapFocus) {
        // 折りたたむと`handleExpansionChange`がpathとピンの選択を片付ける。
        isSheetExpanded = false
        focusTask?.cancel()
        switch focus {
        case .area(let area):
            let center = CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude)
            moveCamera(to: .region(MKCoordinateRegion(
                center: center, latitudinalMeters: area.spanMeters, longitudinalMeters: area.spanMeters
            )))
        case .municipality(let code, let prefectureCode):
            // 未訪問の街は地図の外にあることが多いので、その街の形を読み込んでから全体が収まるように寄せる。
            focusTask = Task {
                await puzzleStore.prepareFocusRect(forMunicipality: code, prefectureCode: prefectureCode)
                guard !Task.isCancelled, let rect = puzzleStore.focusRect(forMunicipality: code) else { return }
                moveCamera(to: .rect(rect))
            }
        case .prefecture(let code):
            // 県の形のうち、どの島(本土・離島)を見せるかを決めるため、その県で記録した場所を基準にする。
            guard let coordinate = savedPlaces.first(where: { $0.municipality?.prefectureCode == code })?.coordinate else {
                return
            }
            focusTask = Task {
                await puzzleStore.prepareFocusRect(forPrefecture: code)
                guard !Task.isCancelled else { return }
                if let rect = puzzleStore.focusRect(forPrefecture: code, containing: coordinate) {
                    moveCamera(to: .rect(rect))
                } else {
                    let span = Self.prefectureFallbackSpanMeters
                    moveCamera(to: .region(MKCoordinateRegion(center: coordinate, latitudinalMeters: span, longitudinalMeters: span)))
                }
            }
        }
    }

    private func moveCamera(to position: MapCameraPosition) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: Self.areaFocusAnimationDuration)) {
            cameraPosition = position
        }
        _ = noteCameraMove(duration: Self.areaFocusAnimationDuration)
    }

    private func expandedRoutes(for place: SavedPlace) -> [MapSheetRoute] {
        var routes: [MapSheetRoute] = []
        if let municipality = place.municipality {
            routes.append(.prefecture(code: municipality.prefectureCode, name: municipality.prefectureName))
        }
        routes.append(.municipalityDetail(place))
        return routes
    }

    private func refreshLocation() {
        guard !viewModel.isBusy else { return }
        focusTask?.cancel()
        // 取り直すと現在地そのものが変わりうるため、前の場所への「更新済み」を残さない。
        rerecordConfirmation = nil
        actionTask = Task {
            await viewModel.refresh(municipalities: municipalities)
            guard let location = viewModel.currentLocation, selectedPlaceID == nil else { return }
            // 現在地の点だけでなく、今いる区域(都道府県の表示なら都道府県)全体が収まる縮尺で見せる。
            // 自分がどの区域のどのあたりにいるかが一目で分かるようにするため。
            if let municipality = viewModel.currentVisit?.municipality {
                requestAreaFocus(on: municipality, at: location.coordinate)
            } else {
                focusMap(on: location.coordinate)
            }
        }
    }

    /// 誘いシート(MunicipalityFirstVisitSheet)の「記録する」。初めての都道府県なら、記録する前に特別感のある確認シートを挟む。
    private func handleSaveTap() {
        if isFirstPrefectureVisit {
            performAfterJapanIntro { presentPrefectureIntro() }
        } else {
            performAfterJapanIntro { saveVisit(trigger: .firstVisitInvitation) }
        }
    }

    /// フッターの「再記録」。`handleSaveTap`の前処理は再記録では常に素通りになるため挟まない。
    /// フッターは「日本」の儀式を済ませた後にしか出ない(performAfterJapanIntroは即実行になる)うえ、
    /// このボタンは訪問済みの場所でしか出ず、その都道府県も必ず記録済み(isFirstPrefectureVisitがfalse)なため。
    private func handleRerecordTap() {
        saveVisit(trigger: .rerecordButton)
    }

    /// 現在地が初めての都道府県に変わったら、記録ボタンを待たずに真っ先にこのシートを見せる。
    /// ピン選択中や旅の記録を広げている最中、設定を開いている最中は、そちらの表示を優先して割り込まない。
    private func handlePrefectureVisitChange() {
        guard !isSheetExpanded, !isSettingsPresented, selectedPlace == nil, isFirstPrefectureVisit else { return }
        performAfterJapanIntro { presentPrefectureIntro() }
    }

    /// 現在地が初めての市区町村に変わったら、記録ボタンを待たずに誘いのシートを見せる。
    /// 都道府県ごと初めての場合は、先にそちらの儀式(handlePrefectureVisitChange)を優先し、
    /// ここでは割り込まない(confirmPrefectureVisit側で確認後に改めてこの誘いへ繋げる)。
    /// `viewModel.currentVisit`はrefresh中と誘いシート経路のsave中に一旦nilへ戻ってから再設定される
    /// (再記録のsaveでは保存前の値を残すが、失敗・中断した場合はnilになる)ため、そのnilへの
    /// 変化でも`municipality.code`のonChangeは発火する。nilの間は「未訪問」と誤判定してしまう
    /// (isCurrentPlaceVisitedがfalseを返す)ため、currentVisitがある時だけ動くよう明示的に絞る。
    /// - Parameter pulsesFirst: 現在地の区域が変わったとき(onChange)だけtrue。未訪問の区域に入ったことを
    ///   先に地図の縁取りの脈打ちで見せ、終わってから誘う。脈打ちを見送った場合はすぐに戻るので、従来どおりすぐに誘う。
    ///   シートを折りたたんだ時の回収(handleExpansionChange)では脈打たず、すぐに誘う。
    private func handleMunicipalityVisitChange(pulsesFirst: Bool = false) {
        guard !isSheetExpanded, !isSettingsPresented, selectedPlace == nil,
              let code = viewModel.currentVisit?.municipality.code,
              !isCurrentPlaceVisited, !isFirstPrefectureVisit
        else { return }
        guard pulsesFirst else {
            performAfterJapanIntro { isMunicipalityInvitationPresented = true }
            return
        }
        Task {
            await areaEffect.playArrivalPulse(code: code) { puzzleStore.boundingRect(forMunicipality: code) }
            // 脈打ちの間に別の区域へ移っていれば、そちらの変化の処理に任せる。シートを広げた等で
            // 誘えなくなっていれば、改めて呼び直した先の条件で見送る(折りたたんだ時に回収される)。
            guard viewModel.currentVisit?.municipality.code == code else { return }
            handleMunicipalityVisitChange()
        }
    }

    /// 「日本を記録する」儀式の初回提示。初回の現在地取得(許可ダイアログへの応答を含む)が終わった後にだけ
    /// 呼ぶこと。応答前に出すと、OS標準の許可ダイアログとこの儀式シートが競合して提示され、
    /// どちらも正しく表示されない(内側のシートが出ず、空のシートだけ残る)ことがある。
    private func presentJapanIntroIfNeeded() {
        guard isActive, !hasRecordedJapan, !isJapanIntroPresented else { return }
        Task {
            // 直前のシート提示アニメーション(またはOS標準の許可ダイアログ)と重ならないよう、
            // 他の儀式シート遷移と同じく一呼吸置く。
            try? await Task.sleep(for: .milliseconds(350))
            // 日本は都道府県を束ねる単位なので、地図も都道府県の表示で迎える。カメラは現在地のまま動かさない
            // (今いる場所から旅が始まることを見せるため。`waitForMapToSettleBeforeJapanIntro`参照)。
            preferredProgressPage = .prefectures
            isJapanIntroPresented = true
        }
    }

    /// 初めての都道府県の儀式を出す。記録するのは都道府県なので、地図を都道府県の表示にして県全体へ寄せ、
    /// 確定したときの塗りがはまる演出を県の単位で見せる。この後の市区町村の誘いでは市区町村の表示へ戻す
    /// (`confirmPrefectureVisit`)。初回は日本→都道府県→市区町村の順に記録するので、地図の単位もそれに合わせる。
    private func presentPrefectureIntro() {
        if let municipality = viewModel.currentVisit?.municipality, let location = viewModel.currentLocation {
            preferredProgressPage = .prefectures
            requestAreaFocus(on: municipality, at: location.coordinate, zoomingTo: .prefectures)
        }
        isPrefectureIntroPresented = true
    }

    /// 地図が現在地へ移動し終えたら「日本」の儀式を出すよう待ち合わせる。移動完了は`handleCameraSettled`で
    /// 受け取るが、通知が来ない場合に備えて上限時間を過ぎたら待たずに出す。
    private func waitForMapToSettleBeforeJapanIntro(at coordinate: CLLocationCoordinate2D) {
        guard !hasRecordedJapan else { return }
        japanIntroCameraTarget = coordinate
        Task {
            try? await Task.sleep(for: Self.cameraSettleTimeout)
            guard japanIntroCameraTarget != nil else { return }
            japanIntroCameraTarget = nil
            presentJapanIntroIfNeeded()
        }
    }

    /// 都道府県ページのままユーザーが市区町村の縮尺まで拡大したら、市区町村ページ(パズル表示)に切り替える。
    ///
    /// アプリが動かしたカメラ(現在地・区域へ寄せる移動)では切り替えない。起動直後の現在地への寄せ(1,200m四方)で
    /// 毎回市区町村ページになり、ユーザーが選んだ都道府県ページが保てなくなるため。
    /// `positionedByUser`は、ユーザーの操作でカメラが動いたときにMapが`cameraPosition`へ書き戻す値。
    /// ヘッダーの切り替え操作(`progressPageBinding`)と違ってカメラは寄せ直さない。ユーザーが自分で合わせた縮尺を崩さないため。
    private func switchToMunicipalityPageIfZoomedIn(scale: BoundaryMapScale) {
        guard cameraPosition.positionedByUser,
              progressPage == .prefectures,
              // 都道府県が分からない間は市区町村ページを出せない(`progressPage`参照)。
              headerPrefecture != nil,
              MapProgressPageZoomPolicy.shouldSwitchToMunicipalities(visibleWidthMeters: scale.visibleWidthMeters)
        else { return }
        // 待っている区域への寄せ(都道府県全体へ引く移動)が後から走ると、ユーザーが寄せた縮尺を崩すため取り消す。
        focusTask?.cancel()
        preferredProgressPage = .municipalities
    }

    private func handleCameraSettled(at center: CLLocationCoordinate2D) {
        guard let target = japanIntroCameraTarget else { return }
        let distance = CLLocation(latitude: center.latitude, longitude: center.longitude)
            .distance(from: CLLocation(latitude: target.latitude, longitude: target.longitude))
        // 現在地へ動かす前のカメラ(初期表示)が止まった通知は無視し、現在地に着いた時だけ扱う。
        guard distance <= Self.cameraArrivalTolerance else { return }
        japanIntroCameraTarget = nil
        Task {
            try? await Task.sleep(for: Self.mapSettleDelay)
            presentJapanIntroIfNeeded()
        }
    }

    /// 都道府県・市区町村どちらの初訪問儀式よりも先に、「日本」を記録する儀式を一度だけ挟む。
    /// 既に記録済みなら`action`をそのまま実行し、まだなら`action`を預けておく。日本の儀式そのものは
    /// ここでは出さず、初回の現在地取得と地図の移動が終わった時点で出す(その前に地図を見せるため)。
    private func performAfterJapanIntro(_ action: @escaping () -> Void) {
        guard !hasRecordedJapan else {
            action()
            return
        }
        pendingAfterJapanIntro = action
    }

    /// 日本の儀式を確定したら、フラグを立ててフッターを出し、割り込む前に本来起ころうとしていた処理を続行する。
    /// 割り込んだ処理が無く、現在地もまだ解決できていなければ(取得の失敗など)、ここで取り直す。
    private func confirmJapanIntro() {
        hasRecordedJapan = true
        isJapanIntroPresented = false
        let action = pendingAfterJapanIntro
        pendingAfterJapanIntro = nil
        Task {
            // フッターはフラグを立てた時点で現れる(isFooterVisible)。次の儀式シートは、直前の「日本」の
            // シートのdismissアニメーションと重ならないよう、一呼吸置いてから出す。
            try? await Task.sleep(for: .milliseconds(350))
            if let action {
                action()
            } else if viewModel.currentVisit == nil {
                refreshLocation()
            }
        }
    }

    /// 都道府県の記録と市区町村の記録は完全に独立している。ここでは都道府県だけを記録し、
    /// 現在地の市区町村自体は(この後改めて「この場所を記録する」を押すまで)保存しない。
    /// 都道府県ごと初めての場合、市区町村も必ず未訪問なので、確認直後にその誘いのシートへ繋げる。
    private func confirmPrefectureVisit() {
        isPrefectureIntroPresented = false
        guard let municipality = viewModel.currentVisit?.municipality else { return }
        let code = municipality.prefectureCode
        var placementPlan: MapAreaPlacementPlan?
        if !visitedPrefectures.contains(where: { $0.code == code }) {
            // 記録前後の段階は、保存がまだ反映されていない今の集計(summary)から求める。
            let request = prefecturePlacementRequest(for: municipality)
            // 保存で@Queryが反映されて先に塗りが変わらないよう、演出が始まるまで記録前の見た目に保つ。
            areaEffect.beginRecording(recordingEmphasis(for: municipality))
            modelContext.insert(VisitedPrefecture(code: code, name: municipality.prefectureName))
            do {
                try modelContext.save()
                // 保存できた時だけ演出と触覚を出す。失敗して巻き戻した記録を「記録できた」と体で伝えないため。
                // 触覚は儀式シートの中ではなく演出側で鳴らす(シートは記録と同時に閉じるため、中に付けると
                // 閉じる途中で取り除かれて鳴らないことがある)。
                placementPlan = MapAreaPlacementPolicy().plan(for: request)
            } catch {
                modelContext.rollback()
                areaEffect.cancelRecording()
            }
        }
        Task {
            if let placementPlan {
                // 都道府県の表示では、塗りがはまるのを見届けてから次の誘いに繋げる。演出を省く場合も、
                // 直前のシートのdismissアニメーションと重ならない一呼吸(350ms)を置いてから戻ってくる。
                await areaEffect.play(placementPlan, cameraArrival: nil)
            } else {
                // 直前のシートのdismissアニメーションと重ならないよう、一呼吸置いてから次の儀式に繋げる。
                try? await Task.sleep(for: .milliseconds(350))
            }
            guard !isCurrentPlaceVisited else { return }
            // 次に記録するのは市区町村なので、地図を市区町村の表示にして区域全体へ寄せてから誘う。
            if let location = viewModel.currentLocation, selectedPlaceID == nil {
                preferredProgressPage = .municipalities
                requestAreaFocus(on: municipality, at: location.coordinate, zoomingTo: .municipalities)
            }
            isMunicipalityInvitationPresented = true
        }
    }

    private func saveVisit(trigger: MapVisitSaveTrigger) {
        guard !viewModel.isBusy else { return }
        // 誘いシートからの記録は、保存の完了(位置の取得に数秒かかる)を待たず、押した時点で記録する区域全体へ
        // 寄せ始める。完了した瞬間に区域全体が見えていて、そこでピースがはまる様子を見届けられるようにするため。
        // 再記録は同じ場所で行うことが多く区域を見せ直す意味が薄いので、従来どおり完了後に現在地へ寄せる。
        let recordingMunicipality = trigger == .firstVisitInvitation ? viewModel.currentVisit?.municipality : nil
        var focusArrival: ContinuousClock.Instant?
        if let recordingMunicipality {
            // 押してから演出が始まるまでは「記録中」として、区域を記録前の見た目に保つ。
            areaEffect.beginRecording(recordingEmphasis(for: recordingMunicipality))
            if let location = viewModel.currentLocation, selectedPlaceID == nil {
                focusArrival = focusMap(onAreaOf: recordingMunicipality, at: location.coordinate)
            }
        }
        let initialCameraArrival = focusArrival
        actionTask = Task {
            var cameraArrival = initialCameraArrival
            let result = await viewModel.save(municipalities: municipalities, context: modelContext, trigger: trigger)
            // saveの完了(operationが.idleに戻る)と同じMainActorの処理の続きで判定する。onChangeで受けると
            // その間に描画が1回挟まり、再記録ボタンが一瞬「再記録」に戻ってから「更新済み」になるため。
            // 演出の材料(記録前後の都道府県の段階)も、summaryが保存を反映する前のここで集める。
            var request: MapAreaPlacementRequest?
            if let result {
                request = placementRequest(for: result)
                handleSaveCompletion(result, trigger: trigger)
            }
            if let location = viewModel.currentLocation, selectedPlaceID == nil {
                if let recordingMunicipality {
                    // 押した時と別の区域で保存された(移動しながら押した等)ときだけ、保存した区域へ寄せ直す。
                    // 保存に失敗した場合は、押した時に寄せた区域(現在地を含む)のまま動かさない。
                    if let savedMunicipality = viewModel.currentVisit?.municipality,
                       savedMunicipality.code != recordingMunicipality.code {
                        cameraArrival = focusMap(onAreaOf: savedMunicipality, at: location.coordinate)
                    }
                } else {
                    cameraArrival = focusMap(on: location.coordinate)
                }
            }
            guard let request, let plan = MapAreaPlacementPolicy().plan(for: request) else {
                // 更新・保存失敗・中断では演出を作らない(記録中の見た目も取り除く)。
                areaEffect.cancelRecording()
                return
            }
            // 演出が終わってからお祝いシートを出す。演出を省く場合も、演出側が直前のシート(誘い)の
            // dismissアニメーションと重ならない一呼吸(350ms)を置いてから戻ってくる(重なるとUIKit側で
            // 提示が正しく反映されないことがある)。演出が途中で取り消されても戻ってくるので、シートは必ず出る。
            await areaEffect.play(plan, cameraArrival: cameraArrival)
            isMunicipalityCelebrationPresented = true
        }
    }

    /// 記録ボタンを押してから演出が始まるまでの見た目。
    private func recordingEmphasis(for municipality: Municipality) -> MunicipalityEmphasis {
        MapAreaPlacementPolicy().recordingEmphasis(
            municipalityCode: municipality.code,
            prefectureCode: municipality.prefectureCode,
            isPrefectureDisplay: progressPage == .prefectures,
            prefectureLevel: prefectureExploration(code: municipality.prefectureCode).map { PrefectureConquestLevel($0) }
                ?? .unvisited
        )
    }

    /// 市区町村を保存した直後の画面の状態から、演出を決めるための材料を集める。
    /// 記録前後の都道府県の段階は、保存がまだ反映されていない集計(summary)に今回の記録を足して求めるため、
    /// saveの完了と同じMainActorの処理の続きで呼ぶこと(summaryの更新はonChange経由で、描画を1回挟んだ後になる)。
    private func placementRequest(for result: MapVisitResult) -> MapAreaPlacementRequest? {
        guard let municipality = viewModel.currentVisit?.municipality else { return nil }
        let prefecture = prefectureExploration(code: municipality.prefectureCode)
        let previousLevel = prefecture.map { PrefectureConquestLevel($0) } ?? .unvisited
        let level = prefecture.map { PrefectureConquestLevel.afterRecording(municipalityCode: municipality.code, in: $0) }
            ?? previousLevel
        return placementRequest(
            record: .municipality(result.kind), municipality: municipality, previousLevel: previousLevel, level: level
        )
    }

    /// 都道府県単独の記録を保存する直前の画面の状態から、演出を決めるための材料を集める。
    private func prefecturePlacementRequest(for municipality: Municipality) -> MapAreaPlacementRequest {
        let prefecture = prefectureExploration(code: municipality.prefectureCode)
        let previousLevel = prefecture.map { PrefectureConquestLevel($0) } ?? .unvisited
        let level = prefecture.map { PrefectureConquestLevel.afterRecordingPrefecture($0) } ?? .started
        return placementRequest(record: .prefecture, municipality: municipality, previousLevel: previousLevel, level: level)
    }

    private func placementRequest(
        record: MapAreaRecord,
        municipality: Municipality,
        previousLevel: PrefectureConquestLevel,
        level: PrefectureConquestLevel
    ) -> MapAreaPlacementRequest {
        let isPrefectureDisplay = progressPage == .prefectures
        let loadedRect = isPrefectureDisplay
            ? puzzleStore.boundingRect(forPrefecture: municipality.prefectureCode)
            : puzzleStore.boundingRect(forMunicipality: municipality.code)
        return MapAreaPlacementRequest(
            record: record,
            municipalityCode: municipality.code,
            prefectureCode: municipality.prefectureCode,
            isPrefectureDisplay: isPrefectureDisplay,
            previousPrefectureLevel: previousLevel,
            prefectureLevel: level,
            reduceMotion: reduceMotion,
            isSheetExpanded: isSheetExpanded,
            hasSelectedPlace: selectedPlaceID != nil,
            isBoundaryLoaded: loadedRect != nil
        )
    }

    private func prefectureExploration(code: String) -> PrefectureExploration? {
        summary.prefectures.first { $0.code == code }
    }

    /// 保存完了時の見せ方を、完了した時点のシート・ピン選択の状態で決める。初訪問・節目(.none)は
    /// `saveVisit`が地図の演出を待ってから儀式シートを出すので、ここでは何もしない。
    private func handleSaveCompletion(_ result: MapVisitResult, trigger: MapVisitSaveTrigger) {
        let feedback = MapVisitFeedbackPolicy().updateFeedback(
            for: result.kind,
            trigger: trigger,
            isSheetExpanded: isSheetExpanded,
            hasSelectedPlace: selectedPlace != nil
        )
        switch feedback {
        case .none:
            return
        case .inlineConfirmation:
            // 更新なので記録は既に存在し、同じSavedPlaceが上書きされている(persistentModelIDは変わらない)。
            // 見つからないことは想定していないが、その場合はボタンを「再記録」へ直接戻し、読み上げだけ行う。
            if let code = viewModel.currentVisit?.municipality.code,
               let place = savedPlaces.first(where: { $0.municipality?.code == code }) {
                rerecordConfirmation = MapRerecordConfirmation(
                    placeID: place.persistentModelID, placeName: place.displayName
                )
            }
            announceVisitUpdate(result)
        case .announcementOnly:
            announceVisitUpdate(result)
        }
    }

    /// 更新は画面の表示だけでは(シートを広げている等で)目に入らないことがあるため、完了時に1回だけ読み上げる。
    private func announceVisitUpdate(_ result: MapVisitResult) {
        AccessibilityNotification.Announcement("\(result.municipalityName)の訪問記録を更新しました").post()
    }

    /// 現在地などの地点へ地図を寄せ、移動が終わる予定の時刻を返す。
    @discardableResult
    private func focusMap(on coordinate: CLLocationCoordinate2D) -> ContinuousClock.Instant {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: Self.focusAnimationDuration)) {
            cameraPosition = .region(MKCoordinateRegion(
                center: coordinate, latitudinalMeters: Self.focusSpanMeters, longitudinalMeters: Self.focusSpanMeters
            ))
        }
        return noteCameraMove(duration: Self.focusAnimationDuration)
    }

    /// 区域全体(都道府県の表示なら都道府県全体)へ地図を寄せ、移動が終わる予定の時刻を返す。
    /// 記録する時・現在地ボタン・ピンの選択・表示の切り替え・起動直後の現在地で使う。
    /// `page`は寄せる単位。省略時は表示中のページに合わせる。
    /// 区域の形がまだ読み込まれていなければ(今の表示範囲から遠い等)、従来どおり現在地を中心に寄せる。
    @discardableResult
    private func focusMap(
        onAreaOf municipality: Municipality, at coordinate: CLLocationCoordinate2D, page: MapProgressPage? = nil
    ) -> ContinuousClock.Instant {
        let areaRect = switch page ?? progressPage {
        case .municipalities: puzzleStore.focusRect(forMunicipality: municipality.code, containing: coordinate)
        case .prefectures: puzzleStore.focusRect(forPrefecture: municipality.prefectureCode, containing: coordinate)
        }
        // 縮尺の変化が大きいほど長く動かす。一定の長さだと県全体まで引く移動が一瞬で終わり、
        // 「パッと切り替わった」ように見えるため(`MapCameraMoveDuration`参照)。
        let duration = areaRect.map { MapCameraMoveDuration.duration(from: visibleMapRect, to: $0) }
            ?? Self.areaFocusAnimationDuration
        withAnimation(reduceMotion ? nil : .easeInOut(duration: duration)) {
            if let areaRect {
                // `.rect`も`.region`と同じく、safeAreaPaddingで空けた下側(シートの分)を避けて矩形を収める
                // (iOS 26のシミュレータで、下に300pt空けると矩形が残りの範囲の中央に収まることを実測)。
                // そのため矩形の下側を広げる補正はしていない。
                cameraPosition = .rect(areaRect)
            } else {
                cameraPosition = .region(MKCoordinateRegion(
                    center: coordinate, latitudinalMeters: Self.focusSpanMeters, longitudinalMeters: Self.focusSpanMeters
                ))
            }
        }
        return noteCameraMove(duration: duration)
    }

    /// アプリが地図を動かし始めたことを演出側に伝える。移動が終わるまで脈打ちを始めないようにするため。
    private func noteCameraMove(duration: TimeInterval) -> ContinuousClock.Instant {
        let arrival = ContinuousClock.now + (reduceMotion ? .zero : .seconds(duration))
        areaEffect.noteCameraMove(arrivingAt: arrival)
        return arrival
    }
}

/// 初回の現在地取得を始め直すきっかけ。画面が有効になった時(チュートリアルを閉じた等)と、
/// マスタが読み込まれて市区町村が揃った時のどちらでも走らせる。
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

private struct InitialLocationTrigger: Equatable {
    let isActive: Bool
    let municipalityCount: Int
}

/// 再記録の完了を見せている間の状態。段階はMapScreenの`.task(id:)`が時間の経過で進める。
private struct MapRerecordConfirmation {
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

/// 展開シート内の遷移先。折りたたみ中の選択状態から、広げたときに積み直すための値。
private enum MapSheetRoute: Hashable {
    /// 都道府県の市区町村の一覧。
    case prefecture(code: String, name: String)
    /// 東京23区の制覇率のページ(1.8.0 (32))。東京都の一覧の上に積む。
    case tokyoSpecialWards
    case municipalityDetail(SavedPlace)
    case currentMunicipalityDetail(Municipality)
    /// 政令指定都市まるごとの詳細(区の一覧)。`code`は市そのものの行政区域コード(例: 名古屋市 23100)。
    case designatedCityDetail(code: String)
    case badgeCollection
    case badge(BadgeID)

    /// 選んだピン(記録した場所)の詳細か。
    var isPlaceDetail: Bool {
        if case .municipalityDetail = self { true } else { false }
    }

    /// バッジ図鑑・バッジの詳細か。地図と並べて見るものではないので、中段の高さを持たせない。
    var isBadge: Bool {
        switch self {
        case .badgeCollection, .badge: true
        default: false
        }
    }
}

/// バッジ獲得の知らせを出すか確かめ直すきっかけ。出せる状態になった時と、まだ見せていない獲得が変わった時に走らせる。
private struct BadgeAnnouncementTrigger: Equatable {
    let canPresent: Bool
    let pending: BadgeAnnouncement?
}

/// Wikipedia画像のように非同期で後から差し込まれる要素があるシートを、実測した高さに追従させる。
///
/// **必ずシート内容の最上位に付けること。** `if let` などの条件分岐の中身にだけ付けると、初回の
/// 高さは反映されても、分岐後の再計測が`.presentationDetents`側に伝わらなくなり、画像到着後も
/// シートが育たずボタンが見切れたままになる(公式ドキュメントに記載のない挙動)。
private struct MeasuredSheetHeight: ViewModifier {
    @Binding var height: CGFloat

    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .presentationDetents([.height(height)])
    }
}

private extension View {
    func measuredSheetHeight(_ height: Binding<CGFloat>) -> some View {
        modifier(MeasuredSheetHeight(height: height))
    }
}

#Preview {
    MapScreen().modelContainer(for: [SavedPlace.self, Municipality.self, VisitedPrefecture.self], inMemory: true)
}

/// 知らせから開くバッジのシェア画面。`sheet(item:)`に渡すための入れ物。
private struct BadgeShareRequest: Identifiable {
    let id: BadgeID
}

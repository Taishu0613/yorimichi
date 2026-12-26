import MapKit
import SwiftUI

@MainActor @Observable
final class MapViewportState {
    /// 現在地が分かるまでは前回見ていた範囲を見せる(`MapRegionMemory`参照)。初回起動などで無ければ従来どおり自動。
    var cameraPosition: MapCameraPosition = .userLocation(
        followsHeading: false,
        fallback: MapRegionMemory.load().map { .region($0) } ?? .automatic
    )
    @ObservationIgnored var focusTask: Task<Void, Never>?
    /// 区域へ寄せる移動の準備中に止まったカメラの範囲では、ピースを入れ替えない(`MapAreaFocusGate`)。
    let areaFocusGate = MapAreaFocusGate()
    /// 最後にカメラが止まった時の表示範囲。区域へ寄せるアニメーションの長さを、そこからの変化量で決めるために使う。
    var visibleMapRect: MKMapRect?
    var mapHeight: CGFloat = 0
    /// 地図の横幅(pt)。表示範囲と合わせて縮尺(1ptあたりのm)を求めるために使う。
    var mapWidth: CGFloat = 0
    /// ヘッダー(進捗カード+現在地バッジ/戻るボタンの行)の実測高さ。MapKit標準のコンパス/スケール表示が
    /// ここに被らないよう、Mapのセーフエリアをこの分だけ広げる。
    var headerOverlayHeight: CGFloat = 0
    /// フッターの実測高さ。地図のセーフエリアをこの分だけ空け、法的表示とカメラの中心をフッターの上に収める。
    var footerHeight: CGFloat = MapCurrentPlaceCard.barHeight
    /// 「日本」の儀式を出す前に、地図のカメラが移動し終えるのを待っている目的地。nilなら待っていない。
    var japanIntroCameraTarget: CLLocationCoordinate2D?

    @ObservationIgnored var introWait: Task<Void, Never>?

    func cancel() {
        focusTask?.cancel()
        focusTask = nil
        introWait?.cancel()
        introWait = nil
        japanIntroCameraTarget = nil
    }
}

@MainActor @Observable
final class MapSheetState {
    var sheetDetent: PresentationDetent = .large
    /// 旅の記録のシートを開いているか。閉じている間は地図の下にフッター(旅の記録のバー+設定ボタン)だけを浮かせる。
    /// 以前はシートを常に出したまま1行の高さに折りたたんでいたが、シートは1枚のガラスの面にしかならず、
    /// Apple Musicのタブバーのように旅の記録と設定を別々のガラスに分けられないため、閉じたときはフッターに任せる。
    var isSheetExpanded = false
    var sheetPath: [MapSheetRoute] = []
    /// 起動・案内画面の終了を待つ間も、タップされた街を現在地と区別する。
    var pendingTravel: TravelDetailLink.Destination?
    /// リンクから来た人に「旅行を開始」の操作をまだ見せていないか。初回の案内や誘いのシートが済んで
    /// ボタンが見えるまで待つため、見せ終わるか旅行が始まるまで残す。
    var isTripGuidePending = false

    enum TravelArrival: Equatable {
        /// 現在地を確かめている途中。記録に誘うべき街かがまだ分からない。
        case wait
        /// 今いる未記録の街。地図が出す記録の誘いに任せる。
        case invite
        case open
    }

    /// 未記録の街にいる間は記録を優先し、見送った後や街を離れた後は詳細を開く。
    static func arrival(code: String, isRecorded: Bool, currentCode: String?, deferredCode: String?, isLocating: Bool) -> TravelArrival {
        if isRecorded { return .open }
        guard let currentCode else { return isLocating ? .wait : .open }
        return currentCode == code && deferredCode != code ? .invite : .open
    }
    /// 旅の記録をシートではなく地図の横の欄に出しているか(横に広い大きな画面。iPhone Duoを開いたとき・iPadの横向き)。
    /// 欄は常に見えているので、並べている間は`isSheetExpanded`をfalseのままにし、`sheetPath`をそのまま欄に見せる。
    /// 儀式・誘い・知らせは「シートを広げている間は待つ」判定(`isSheetExpanded`)を見ているので、欄を見ていても待たずに出る。
    private(set) var usesSidePanel = false
    /// フッター右端の歯車から開く設定画面。開いている間は儀式・誘いのシートを出さず、閉じた時に回収する。
    var isSettingsPresented = false {
        didSet { if isSettingsPresented { cancelPending() } }
    }

    @ObservationIgnored private var pendingPath: [MapSheetRoute]?

    @ObservationIgnored private var delayedPresentation: Task<Void, Never>?

    /// 欄に並べている間は、呼び出し側が先に確定させた`sheetPath`がそのまま欄に出るので、シートは開かない。
    func present(at detent: PresentationDetent) {
        stopWaiting()
        sheetDetent = detent
        guard !usesSidePanel else { return }
        isSheetExpanded = true
    }

    /// 欄とシートを切り替える。画面の広さが変わったとき(iPhone Duoを開く・閉じる、iPadを回す)に呼ぶ。
    /// 見ていた階層は切り替えても捨てない。シートで見ていた階層は欄へ移し、欄で奥の階層を見ていたら同じ階層をシートで見せ続ける。
    /// 欄で一覧(旅の記録の最初の画面)を見ていただけなら、狭い画面では地図だけに戻す。
    func setUsesSidePanel(_ newValue: Bool) {
        guard usesSidePanel != newValue else { return }
        stopWaiting()
        usesSidePanel = newValue
        if newValue {
            isSheetExpanded = false
        } else if !sheetPath.isEmpty {
            isSheetExpanded = true
        }
    }

    func presentAfterDismissal() {
        stopWaiting()
        // 欄に並べている間は、積んだ経路がもう欄に見えているので待たない。
        guard !usesSidePanel else { return }
        let expected = sheetPath
        pendingPath = expected
        delayedPresentation = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            guard let self, !Task.isCancelled, self.sheetPath == expected,
                  !self.isSheetExpanded, !self.isSettingsPresented else { return }
            self.present(at: .large)
        }
    }

    /// 詳細の先積みを中断した時だけ余白を戻す。後から選ばれた経路は維持する。
    func cancelPending() {
        if !isSheetExpanded, let pendingPath, sheetPath == pendingPath {
            sheetPath = []
        }
        stopWaiting()
    }

    private func stopWaiting() {
        pendingPath = nil
        delayedPresentation?.cancel()
        delayedPresentation = nil
    }

    func reset() {
        stopWaiting()
        sheetPath = []
    }
}

@MainActor @Observable
final class MapVisitPresentation {
    // 測位をやり直す一瞬のnilや設定の開閉では、見送った街を再び勧めない。
    private(set) var deferredCode: String?

    func deferVisit(code: String) {
        deferredCode = code
        arrivalTask?.cancel()
        isMunicipalityInvitationPresented = false
        isPrefectureIntroPresented = false
    }

    func updateDestination(_ code: String?) {
        if let code, code != deferredCode { deferredCode = nil }
    }

    func resumeVisit() {
        deferredCode = nil
    }

    var isJapanIntroPresented = false
    var isPrefectureIntroPresented = false
    var isMunicipalityInvitationPresented = false
    var isMunicipalityCelebrationPresented = false
    /// 各儀式シートの実測高さ。Wikipedia画像が非同期で後から差し込まれて縦に伸びるため、
    /// 固定値ではなく実測してシートの高さに反映する(初期値は画像0枚の時の見た目に合わせてある)。
    /// 「日本」の儀式シートだけは帯の場所を最初から確保した固定の高さにしている(presentationHeight参照)。
    var prefectureIntroHeight: CGFloat = 340
    /// 再記録の完了を「更新済み」ボタンとピンの吹き出しで見せている間の状態。nilなら見せていない。
    /// 保存中かどうかはMapViewModel.operationが持ち、ここは完了後の表示だけを持つ。表示してよいかが
    /// シートの展開・ピンの選択というこの画面の状態に依存するため、ViewModelではなくここで持つ。
    var rerecordConfirmation: MapRerecordConfirmation?
    var municipalityInvitationHeight: CGFloat = 360
    var municipalityCelebrationHeight: CGFloat = 360

    var isPresentingCeremony: Bool {
        isMunicipalityCelebrationPresented || isPrefectureIntroPresented || isJapanIntroPresented
    }

    var isPresentingVisit: Bool {
        isPresentingCeremony || isMunicipalityInvitationPresented
    }

    @ObservationIgnored var introTask: Task<Void, Never>?
    @ObservationIgnored var arrivalTask: Task<Void, Never>?
    @ObservationIgnored var transitionTask: Task<Void, Never>?

    func cancel() {
        introTask?.cancel()
        arrivalTask?.cancel()
        transitionTask?.cancel()
        introTask = nil
        arrivalTask = nil
        transitionTask = nil
    }
}

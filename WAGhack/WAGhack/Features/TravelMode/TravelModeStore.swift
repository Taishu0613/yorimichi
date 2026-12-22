import ActivityKit
import CoreLocation
import Foundation
import Observation
import SwiftData
import UIKit
import os

@MainActor
@Observable
final class TravelModeStore: NSObject {
    typealias Trip = Activity<TravelAttributes>
    typealias Place = TravelAttributes.ContentState

    // 地図を寄せる時だけ使用。座標はライブアクティビティへ渡さず、旅行終了時に破棄する。
    @ObservationIgnored private(set) var confirmedCoordinate: CLLocationCoordinate2D?
    private(set) var place: Place?
    private static let styleKey = "travel.signStyle"
    private(set) var signStyle = TravelSignStyle(rawValue: UserDefaults.standard.string(forKey: styleKey) ?? "") ?? .yorimichi

    func setSignStyle(_ style: TravelSignStyle) {
        guard signStyle != style else { return }
        signStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: Self.styleKey)
        syncSignStyle()
    }

    // 旅行を再作成せず、記録状態・読み物・実測時刻を保持する。
    private func syncSignStyle() {
        guard let trip, var current = place, current.signStyle != signStyle else { return }
        current.signStyle = signStyle
        place = current
        publish(current, id: trip.id)
    }

    private(set) var confirmedCode: String?
    private(set) var arrival: TripCue?
    @ObservationIgnored private var cues = TripCuePolicy()
    @ObservationIgnored private var boundaryPolicy = TravelBoundaryPolicy()
    @ObservationIgnored private var burstTask: Task<Void, Never>?
    @ObservationIgnored private var refreshingLocation = false
    private(set) var isEnding = false
    private(set) var message: String?
    private(set) var needsSettings = false

    weak var wrist: WristBridge?
    let automation = TravelAutomation()
    let borders = BorderNotice()
    private let limit = TripLimitNotice()
    var activityID: String? { trip?.id }
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    private let container: ModelContainer
    private let manager = CLLocationManager()
    private let boundaries = AlertBoundaryLookup()
    private let authorization = ActivityAuthorizationInfo()
    private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "TravelMode")
    @ObservationIgnored private var trip: Trip?
    @ObservationIgnored private var initialFixTask: Task<Void, Never>?
    @ObservationIgnored private var stateTask: Task<Void, Never>?
    @ObservationIgnored private var lookupTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var publishTask: Task<Void, Never>?
    @ObservationIgnored private var pending = AlertLocationBuffer()
    @ObservationIgnored private var flight = FlightDetector.State()
    @ObservationIgnored private var lastCode: String?

    init(container: ModelContainer) {
        self.container = container
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 200
        manager.showsBackgroundLocationIndicator = true
        // 静止後も出発を検知できるよう、明示的な旅行セッション中だけ継続する。
        manager.pausesLocationUpdatesAutomatically = false
    }

    /// ユーザーが前面に戻った時だけ、システムに残っている旅行を再開する。
    func refresh() {
        guard !isEnding else { return }
        cues.resumed(at: .now)
        if needsSettings && canTrack() {
            needsSettings = false
            message = nil
        }
        if let trip, !Self.isOngoing(trip.activityState) {
            closed(trip.activityState)
        }
        if trip == nil, let existing = Trip.activities.first(where: { Self.isOngoing($0.activityState) }) {
            attach(existing)
        }
        if trip == nil {
            // アプリが動いていない間に時間制限で終わっていれば理由を残し、ロック画面で終了された旅行の予約は消す。
            if TripLimitNotice.isLimit(systemEnded: false, startedAt: limit.startedAt, now: .now) {
                message = TripLimitNotice.explanation
            }
            limit.cancel()
        }
        if trip != nil && !canTrack() { stop() }
        if let trip, let place, Date.now.timeIntervalSince(place.updatedAt) >= 15 {
            beginBurst(for: trip.id)
        }
        refreshGuide()
    }

    // 初回・定期再確認・境界付近のタイマーが互いの測位設定を上書きしないようにする。
    private func applyTrackingMode() {
        manager.desiredAccuracy = burstTask == nil ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyNearestTenMeters
        if burstTask != nil || initialFixTask != nil || refreshingLocation {
            manager.distanceFilter = kCLDistanceFilterNone
        } else {
            manager.distanceFilter = 200
        }
    }

    private func beginBurst(for id: String) {
        guard burstTask == nil, boundaryPolicy.beginBurst(at: .now) else { return }
        burstTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(20)) } catch { return }
            guard let self, self.trip?.id == id else { return }
            self.endBurst()
        }
        applyTrackingMode()
    }

    private func endBurst() {
        burstTask?.cancel()
        burstTask = nil
        applyTrackingMode()
    }

    private(set) var signRequest: UUID?
    // 初回測位が通知の許可ダイアログと重なっても、地図に戻ったときに一度だけ表示する。
    @ObservationIgnored private var departureAt: Date?

    func takeDepartureSign() -> Bool {
        guard let departureAt, place?.guide != nil, !isEnding else { return false }
        self.departureAt = nil
        return abs(departureAt.timeIntervalSinceNow) < 30
    }

    func showTripSign() {
        guard trip != nil, !isEnding else { return }
        TripHaptic.play()
        signRequest = UUID()
    }

    func startByTap() {
        let previous = activityID
        start()
        if previous == nil && activityID != nil { TripHaptic.play() }
    }

    func stopByTap() {
        guard trip != nil, !isEnding else { return }
        TripHaptic.play()
        stop()
    }

    func start(automatic: Bool = false) {
        refresh()
        guard trip == nil, !isEnding else { return }
        if manager.authorizationStatus == .notDetermined {
            manager.requestWhenInUseAuthorization()
            message = "位置情報を許可してから、もう一度開始してください。"
            return
        }
        guard canTrack() else { return }
        message = nil
        var initial = Place(prefectureCode: "", prefecture: "", municipality: "", updatedAt: .now)
        do {
            initial.signStyle = signStyle
            let activity = try Trip.request(
                attributes: TravelAttributes(),
                content: ActivityContent(state: initial, staleDate: nil),
                pushType: nil
            )
            attach(activity)
            if trip?.id == activity.id { departureAt = .now }
            if !automatic && trip?.id == activity.id { borders.check(request: true) }
            if trip?.id == activity.id { limit.begin(requestsPermission: !automatic) }
            if trip?.id == activity.id { automation.began(id: activity.id, automatic: automatic) }
        } catch {
            logger.error("旅行モードの開始失敗: \(String(describing: error), privacy: .private)")
            message = "旅行モードを開始できませんでした。しばらくしてからもう一度お試しください。"
        }
    }

    private func canTrack() -> Bool {
        if !authorization.areActivitiesEnabled {
            message = "設定で「よりみち」のライブアクティビティを許可してください。"
        } else if ![.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) {
            message = "設定で位置情報の利用を「このアプリの使用中」の間、許可してください。"
        } else if manager.accuracyAuthorization != .fullAccuracy {
            message = "市区町村を判定するため、設定で「正確な位置情報」をオンにしてください。"
        } else {
            return true
        }
        needsSettings = true
        return false
    }

    static func isOngoing(_ state: ActivityState) -> Bool {
        state == .active || state == .stale
    }

    private func attach(_ activity: Trip) {
        trip = activity
        place = activity.content.state
        syncSignStyle()
        borders.reset()
        wrist?.setTrip(activity.id)
        guard canTrack() else { stop(); return }
        stateTask = Task { [weak self] in
            for await state in activity.activityStateUpdates {
                guard let self, !Task.isCancelled, self.trip?.id == activity.id else { return }
                if !Self.isOngoing(state) {
                    self.closed(state)
                    return
                }
            }
        }
        // 自動記録とバックアップ復元は別のModelContextでも保存される。
        let saves = NotificationCenter.default.notifications(named: ModelContext.didSave)
        saveTask = Task { [weak self] in
            for await _ in saves.map({ _ in true }) {
                guard !Task.isCancelled, let self, self.trip?.id == activity.id else { return }
                self.refreshGuide()
            }
        }
        manager.allowsBackgroundLocationUpdates = true
        scheduleLocationRefresh(for: activity.id)
        // 開始時に古い位置しか届かなくても、200m移動するまで待たせない。
        manager.distanceFilter = kCLDistanceFilterNone
        manager.startUpdatingLocation()
        initialFixTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(30))
            } catch { return }
            guard let self, self.trip?.id == activity.id else { return }
            self.initialFixTask = nil
            self.applyTrackingMode()
            if self.lastCode == nil && self.message == nil {
                self.message = "市区町村を確認できていません。見通しのよい場所で移動すると再び確認します。"
            }
        }
    }

    // 通常は200m間隔。停車などで測位が途切れた時だけ短く距離制限を緩める。
    // 同じ街でも実際の測位と境界照合に成功した場合にだけ表示を更新する。
    private func scheduleLocationRefresh(for id: String) {
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let updated = self?.place?.updatedAt else { return }
                let delay = max(60, updated.addingTimeInterval(180).timeIntervalSinceNow)
                do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                guard self?.trip?.id == id else { return }
                if self?.place?.updatedAt != updated { continue }
                self?.refreshingLocation = true
                self?.applyTrackingMode()
                do { try await Task.sleep(for: .seconds(12)) } catch { return }
                guard self?.trip?.id == id else { return }
                self?.refreshingLocation = false
                self?.applyTrackingMode()
                do { try await Task.sleep(for: .seconds(120)) } catch { return }
            }
        }
    }

    var canLocateDuringTrip: Bool {
        guard let trip else { return false }
        return Self.isOngoing(trip.activityState) && manager.allowsBackgroundLocationUpdates
    }

    /// 再起動直後に終了だけ求められた場合は、測位を再開せずに残った表示を閉じる。
    func endFromShortcut() async -> Bool {
        guard !isEnding, let current = trip ?? Trip.activities.first(where: { Self.isOngoing($0.activityState) }) else {
            return false
        }
        isEnding = true
        defer { isEnding = false }
        disconnect()
        await Self.endActivity(id: current.id)
        return true
    }

    /// アプリの操作以外で表示が終わった時。iOSの時間制限なら知らせ、ロック画面で消された時は黙って止める。
    private func closed(_ state: ActivityState) {
        let limited = TripLimitNotice.isLimit(systemEnded: state == .ended, startedAt: limit.startedAt, now: .now)
        disconnect()
        guard limited else { return }
        message = TripLimitNotice.explanation
        if UIApplication.shared.applicationState != .active { limit.post() }
    }

    func stop(expired: Bool = false) {
        guard let trip else { return }
        isEnding = true
        disconnect(expired: expired)
        Task {
            await Self.endActivity(id: trip.id)
            isEnding = false
        }
    }

    private func disconnect(expired: Bool = false) {
        refreshTask?.cancel()
        refreshTask = nil
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
        initialFixTask?.cancel()
        initialFixTask = nil
        refreshingLocation = false
        endBurst()
        boundaryPolicy = TravelBoundaryPolicy()
        confirmedCode = nil
        cues = TripCuePolicy()
        arrival = nil
        signRequest = nil
        departureAt = nil
        stateTask?.cancel()
        stateTask = nil
        lookupTask?.cancel()
        lookupTask = nil
        saveTask?.cancel()
        saveTask = nil
        publishTask?.cancel()
        publishTask = nil
        pending = AlertLocationBuffer()
        flight = FlightDetector.State()
        lastCode = nil
        trip = nil
        confirmedCoordinate = nil
        place = nil
        borders.reset()
        limit.cancel()
        wrist?.setTrip(nil)
        automation.ended(expired: expired)
    }

    private func process(_ location: CLLocation, for activity: Trip) async {
        let result = FlightDetector().evaluate(.init(location), state: flight)
        flight = result.updatedState
        guard !result.isFlying else {
            if burstTask != nil { endBurst() }
            return
        }
        let boundary = await boundaries.travelLookup(location)
        // 終了直後に前の旅行の結果が返っても、新しい旅行を更新しない。
        guard !Task.isCancelled, trip?.id == activity.id,
              AlertLocationBuffer.isUsable(location, now: .now) else { return }
        guard Self.isOngoing(activity.activityState) else { closed(activity.activityState); return }
        guard canTrack() else { stop(); return }
        if case .near = boundary {
            beginBurst(for: activity.id)
        } else if case .inside = boundary, burstTask != nil {
            endBurst()
        }
        guard let code = boundaryPolicy.displayCode(for: boundary, fix: location, current: lastCode) else {
            if boundary == .unavailable { message = "この場所の市区町村を確認できませんでした。" }
            return
        }
        message = nil
        let confirmed = boundary == .inside(code)
        // 表示が先に切り替わった場合も、確定時の県境通知とWatch送信は省略しない。
        guard let place, (confirmed && confirmedCode != code) ||
                Self.shouldUpdate(code: code, previous: lastCode,
                                  elapsed: location.timestamp.timeIntervalSince(place.updatedAt)) else { return }
        do {
            guard var newPlace = try Self.resolve(code: code, at: location.timestamp, in: ModelContext(container)) else { return }
            newPlace.keepSelection(from: place)
            confirmedCoordinate = confirmed ? location.coordinate : nil
            self.place = newPlace
            lastCode = code
            confirmedCode = confirmed ? code : nil
            if let cue = cues.observe(newPlace, confirmed: confirmed, now: .now) {
                arrival = cue
            }
            if confirmed {
                borders.observe(newPlace)
                wrist?.publish(code: code, at: location.timestamp)
            }
            if initialFixTask != nil || refreshingLocation {
                initialFixTask?.cancel()
                initialFixTask = nil
                refreshingLocation = false
                applyTrackingMode()
            }
            await publish(newPlace, id: activity.id).value
        } catch {
            logger.error("旅行中の街の取得失敗: \(String(describing: error), privacy: .private)")
            message = "街の名前を読み込めませんでした。"
        }
    }

    private func refreshGuide() {
        guard let trip, let place, let code = place.guide?.code else { return }
        do {
            guard var next = try Self.resolve(code: code, at: place.updatedAt, in: ModelContext(container)) else { return }
            next.keepSelection(from: place)
            guard next != place else { return }
            self.place = next
            cues.refresh(next)
            publish(next, id: trip.id)
        } catch {
            logger.error("旅行中の記録の再取得失敗: \(String(describing: error), privacy: .private)")
            message = "記録状態を更新できませんでした。"
        }
    }

    func toggleLegend(tripID: String, code: String) async {
        guard !isEnding else { return }
        // 画面を閉じた後のIntent起動では測位を開始せず、対象の表示だけを更新する。
        if trip == nil { await publishTask?.value }
        let current = trip ?? Trip.activities.first(where: { $0.id == tripID })
        guard let current, current.id == tripID, Self.isOngoing(current.activityState) else { return }
        var next = place ?? current.content.state
        guard next.toggleLegend(for: code) else { return }
        if trip != nil { place = next }
        await publish(next, id: tripID).value
    }

    // 保存・測位・ボタン操作が重なっても、古い更新が後から画面を上書きしない。
    @discardableResult
    private func publish(_ state: Place, id: String) -> Task<Void, Never> {
        let previous = publishTask
        let task = Task {
            await previous?.value
            guard !Task.isCancelled else { return }
            await Self.updateActivity(id: id, place: state)
        }
        publishTask = task
        return task
    }

    // ActivityはSendableではないため、非同期の操作にはIDと表示用の値だけを渡す。
    @concurrent
    private static func endActivity(id: String) async {
        guard let activity = Trip.activities.first(where: { $0.id == id }) else { return }
        await activity.end(nil, dismissalPolicy: .immediate)
    }

    @concurrent
    private static func updateActivity(id: String, place: Place) async {
        guard let activity = Trip.activities.first(where: { $0.id == id }), !Task.isCancelled else { return }
        await activity.update(ActivityContent(state: place, staleDate: place.updatedAt.addingTimeInterval(300)))
    }

    static func shouldUpdate(code: String, previous: String?, elapsed: TimeInterval) -> Bool {
        // 移動した時はすぐ切り替え、同じ街では時刻だけを毎回書き直さない。
        code != previous || elapsed >= 120
    }

    static func hiragana(_ kana: String) -> String? {
        let normalized = kana.trimmingCharacters(in: .whitespacesAndNewlines).precomposedStringWithCompatibilityMapping
        guard !normalized.isEmpty else { return nil }
        return normalized.applyingTransform(.hiraganaToKatakana, reverse: true)
    }

    static func resolve(code: String, at date: Date, in context: ModelContext) throws -> Place? {
        var query = FetchDescriptor<Municipality>()
        query.predicate = #Predicate { $0.code == code && !$0.isPrefecture }
        query.fetchLimit = 1
        guard let area = try context.fetch(query).first else { return nil }
        let kana = hiragana(area.municipalityKana)
        return Place(prefectureCode: area.prefectureCode, prefecture: area.prefectureName,
                     municipality: area.municipalityName, updatedAt: date,
                     guide: try TravelGuide.load(for: area, context: context),
                     townKana: kana, townRoman: StationRomanization.name(area.municipalityName, kana: kana))
    }
}

// このマネージャーはメインスレッドに生成し、デリゲートも同じRunLoopで受ける。
extension TravelModeStore: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if trip != nil && !canTrack() { stop() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let trip else { return }
        if let latest = locations.last { automation.observe(latest) }
        for location in locations { pending.offer(location, now: .now) }
        guard lookupTask == nil, pending.hasPendingLocation else { return }
        lookupTask = Task { [weak self] in
            guard let self else { return }
            while !Task.isCancelled, self.trip?.id == trip.id, let next = self.pending.take(now: .now) {
                await self.process(next, for: trip)
            }
            if self.trip?.id == trip.id { self.lookupTask = nil }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        guard trip != nil else { return }
        if let issue = error as? CLError {
            if issue.code == .locationUnknown { return }
            if issue.code == .denied {
                message = "位置情報が利用できないため、旅行モードを終了しました。"
                needsSettings = true
                stop()
                return
            }
        }
        logger.error("旅行中の測位失敗: \(String(describing: error), privacy: .private)")
        message = "現在地を確認できませんでした。次の位置情報を待っています。"
    }
}

/// 地図での演出は通知設定から独立し、確定した直前の街だけを参照する。
struct TripCue: Identifiable {
    let id = UUID()
    let previous: TravelAttributes.ContentState
    let code: String
    let kind: TripArrivals.Kind
}

struct TripCuePolicy {
    private var arrivals = TripArrivals()
    private var previous: TravelAttributes.ContentState?
    private var resumedAt = Date.distantPast

    mutating func refresh(_ state: TravelAttributes.ContentState) {
        if previous?.guide?.code == state.guide?.code { previous?.guide = state.guide }
    }

    mutating func resumed(at date: Date) {
        resumedAt = date
    }

    mutating func observe(_ place: TravelAttributes.ContentState, confirmed: Bool, now: Date) -> TripCue? {
        guard confirmed, let code = place.guide?.code,
              place.updatedAt > (previous?.updatedAt ?? .distantPast) else { return nil }
        // 背景中や復帰時に遅れて届いた位置も基準点にはする。後から同じ街を再演出しない。
        defer { previous = place }
        guard let kind = arrivals.observe(code, at: place.updatedAt, town: true, border: true),
              let previous, place.updatedAt > resumedAt,
              abs(now.timeIntervalSince(place.updatedAt)) < 15 else { return nil }
        return TripCue(previous: previous, code: code, kind: kind)
    }
}

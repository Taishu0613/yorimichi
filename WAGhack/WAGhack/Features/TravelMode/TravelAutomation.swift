import ActivityKit
import CoreLocation
import Observation
import UIKit
import UserNotifications

/// 待機中は既存の大幅な位置変化を共有。前面でのみ追加の速度測定を行う。
@MainActor @Observable
final class TravelAutomation: NSObject {
    private enum Key {
        static let enabled = "travel.autoStart"
        static let power = "travel.requiresPower"
        static let end = "travel.autoEnd"
        static let policy = "travel.journey"
        static let notice = "travel.startOffer"
    }

    private let manager = CLLocationManager()
    private let center = UNUserNotificationCenter.current()
    private weak var store: TravelModeStore?
    private weak var monitor: NewMunicipalityAlertMonitor?
    private var flight = FlightDetector.State()
    private var policy = TravelAutomationPolicy()
    private var saved = TravelAutomationPolicy()
    @ObservationIgnored private var timer: Task<Void, Never>?
    private var foreground = false
    private var tapped = false
    private var resumes = false
    private var notificationsAllowed = false
    private var always = false
    private var precise = false
    private var liveAllowed = false
    private(set) var enabled = UserDefaults.standard.bool(forKey: Key.enabled)
    var requiresPower = UserDefaults.standard.object(forKey: Key.power) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(requiresPower, forKey: Key.power)
            configurePower()
            configureMonitoring()
            if !powerSatisfied { clearOffer() }
        }
    }
    var autoEnd = UserDefaults.standard.object(forKey: Key.end) as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(autoEnd, forKey: Key.end)
            scheduleEnd()
        }
    }

    var settingsHint: String? {
        guard enabled else { return nil }
        if !liveAllowed { return "ライブアクティビティを許可してください。" }
        if !precise { return "正確な位置情報を許可してください。" }
        if !always || !notificationsAllowed {
            return "バックグラウンドで開始のお知らせを受け取るには、位置情報の「常に」と通知を許可してください。"
        }
        return nil
    }

    func connect(store: TravelModeStore, monitor: NewMunicipalityAlertMonitor) {
        self.store = store
        self.monitor = monitor
        if let data = UserDefaults.standard.data(forKey: Key.policy),
           let restored = try? JSONDecoder().decode(TravelAutomationPolicy.self, from: data) {
            policy = restored
            saved = restored
        }
        center.delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(powerChanged),
                                               name: UIDevice.batteryStateDidChangeNotification, object: nil)
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 250
        configurePower()
        configureMonitoring()
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: Key.enabled)
        configurePower()
        if !value {
            clearOffer()
            flight = .init()
            if policy.automaticID == nil { policy.lastFast = nil }
            persist()
        }
        configureMonitoring()
        guard value else { return }
        Task {
            _ = try? await center.requestAuthorization(options: [.alert, .sound])
            guard enabled else { return }
            if manager.authorizationStatus == .notDetermined || manager.authorizationStatus == .authorizedWhenInUse {
                manager.requestAlwaysAuthorization()
            }
            updatePermissions()
        }
    }

    private func updatePermissions() {
        always = manager.authorizationStatus == .authorizedAlways
        precise = manager.accuracyAuthorization == .fullAccuracy
        liveAllowed = ActivityAuthorizationInfo().areActivitiesEnabled
        Task {
            let status = await center.notificationSettings().authorizationStatus
            notificationsAllowed = [.authorized, .provisional, .ephemeral].contains(status)
        }
    }

    @objc private func powerChanged() {
        guard enabled && requiresPower else { return }
        configureMonitoring()
        if !powerSatisfied && policy.offeredAt != nil { clearOffer() }
    }

    private func configurePower() {
        let required = enabled && requiresPower
        if UIDevice.current.isBatteryMonitoringEnabled != required {
            UIDevice.current.isBatteryMonitoringEnabled = required
        }
    }

    private var powerSatisfied: Bool {
        !requiresPower || [.charging, .full].contains(UIDevice.current.batteryState)
    }

    func sceneChanged(active: Bool) {
        foreground = active
        if active {
            if enabled { updatePermissions() }
            if let id = policy.automaticID ?? policy.manualID, store?.activityID != id {
                // 起動していない間にロック画面で終了された。
                policy.suppress(at: .now)
                persist()
            }
            scheduleEnd()
        }
        configureMonitoring()
        if active && tapped { acceptOffer() }
        if active && resumes { resumeTrip() }
    }

    private func configureMonitoring() {
        monitor?.setTravelObserver(enabled ? self : nil)
        let authorized = [.authorizedAlways, .authorizedWhenInUse].contains(manager.authorizationStatus)
        if enabled && foreground && authorized && powerSatisfied && store?.activityID == nil {
            manager.startUpdatingLocation()
        } else {
            manager.stopUpdatingLocation()
        }
    }

    func began(id: String, automatic: Bool) {
        policy.manualID = automatic ? nil : id
        policy.automaticID = automatic ? id : nil
        clearOffer()
        configureMonitoring()
        scheduleEnd()
    }

    func ended(expired: Bool) {
        timer?.cancel()
        if enabled || policy.automaticID != nil || policy.manualID != nil {
            policy.finish(expired: expired, at: .now)
            clearOffer()
        }
        configureMonitoring()
    }

    private func scheduleEnd() {
        timer?.cancel()
        guard autoEnd, let id = policy.automaticID, store?.activityID == id else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard let last = self?.policy.lastFast, self?.store?.activityID == id else { return }
                if self?.policy.shouldEnd(id: id, at: .now) == true {
                    self?.store?.stop(expired: true)
                    return
                }
                do { try await Task.sleep(for: .seconds(max(1, last.addingTimeInterval(1800).timeIntervalSinceNow))) }
                catch { return }
            }
        }
    }

    func observe(_ location: CLLocation) {
        guard enabled || policy.automaticID != nil,
              AlertLocationBuffer.isUsable(location, now: .now),
              location.timestamp > (flight.lastSample?.timestamp ?? .distantPast) else { return }
        let reading = FlightDetector.Reading(location)
        let detector = FlightDetector()
        let speed = detector.movingSpeed(reading, previous: flight.lastSample)
        let result = detector.evaluate(reading, state: flight)
        flight = result.updatedState
        guard !result.isFlying, let speed else { return }
        // バックグラウンド再起動後、前面復帰を待たずに削除済みの旅行を認識する。
        if let id = policy.automaticID ?? policy.manualID, store?.activityID == nil,
           !TravelModeStore.Trip.activities.contains(where: { $0.id == id && TravelModeStore.isOngoing($0.activityState) }) {
            policy.suppress(at: .now)
        }
        let previousOffer = policy.offeredAt
        policy.observe(speed: speed, at: location.timestamp)
        if previousOffer != nil && policy.offeredAt == nil { clearOffer() }
        persist()
        guard speed >= HighSpeedTrackingPolicy.minimumSpeed, ready else { return }
        if foreground && UIApplication.shared.applicationState == .active {
            store?.start(automatic: true)
        } else if policy.offeredAt == nil && manager.authorizationStatus == .authorizedAlways {
            offer()
        }
    }

    private var ready: Bool {
        guard enabled, let store, !store.isEnding, store.activityID == nil,
              manager.accuracyAuthorization == .fullAccuracy, ActivityAuthorizationInfo().areActivitiesEnabled,
              policy.eligible(at: .now, powered: powerSatisfied, requiresPower: requiresPower) else { return false }
        return !TravelModeStore.Trip.activities.contains { TravelModeStore.isOngoing($0.activityState) }
    }

    private func offer() {
        let now = Date.now
        policy.offeredAt = now
        persist()
        let content = UNMutableNotificationContent()
        content.title = "高速移動を検知しました"
        content.body = "タップして旅行モードを開始できます。"
        let request = UNNotificationRequest(identifier: Key.notice, content: content, trigger: nil)
        center.add(request) { [weak self] error in
            guard error != nil else { return }
            Task { @MainActor in
                if self?.policy.offeredAt == now { self?.clearOffer() }
            }
        }
    }

    private func acceptOffer() {
        tapped = false
        guard policy.offeredAt != nil, ready else { return }
        store?.start(automatic: true)
    }

    /// 時間制限の通知をタップした時は、利用者の操作として旅行を始め直す。
    private func resumeTrip() {
        resumes = false
        store?.start()
    }

    private func clearOffer() {
        tapped = false
        policy.offeredAt = nil
        center.removePendingNotificationRequests(withIdentifiers: [Key.notice])
        center.removeDeliveredNotifications(withIdentifiers: [Key.notice])
        persist()
    }

    private func persist() {
        guard policy.shouldPersist(comparedTo: saved), let data = try? JSONEncoder().encode(policy) else { return }
        UserDefaults.standard.set(data, forKey: Key.policy)
        saved = policy
    }
}

extension TravelAutomation: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard enabled else { return }
        updatePermissions()
        configureMonitoring()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let location = locations.last { observe(location) }
    }
}

extension TravelAutomation: UNUserNotificationCenterDelegate {
    // 通知を開いた直後、iOSが完了ハンドラ内で画面のスナップショットを更新する。
    // async版は完了が別スレッドに戻るため、全経路でメインアクターから一度だけ返す。
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let identifier = response.notification.request.identifier
        let delivered = response.notification.date
        let isDefault = response.actionIdentifier == UNNotificationDefaultActionIdentifier
        Task { @MainActor in
            defer { completionHandler() }
            guard isDefault, [Key.notice, TripLimitNotice.identifier].contains(identifier) else { return }
            let ready = self.foreground && UIApplication.shared.applicationState == .active
            if identifier == Key.notice {
                self.tapped = true
                if ready { self.acceptOffer() }
            } else if TripLimitNotice.resumes(deliveredAt: delivered, now: .now) {
                self.resumes = true
                if ready { self.resumeTrip() }
            }
        }
    }
}

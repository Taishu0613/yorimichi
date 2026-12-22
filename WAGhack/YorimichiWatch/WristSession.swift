import CoreLocation
import Observation
import UserNotifications
import WatchConnectivity
import WidgetKit
import WatchKit

@MainActor @Observable
final class WristSession: NSObject, WCSessionDelegate, @preconcurrency CLLocationManagerDelegate, UNUserNotificationCenterDelegate {
    enum Status { case connecting, locating, locked, offline, denied, uncertain, ready }
    private(set) var status = Status.connecting
    private(set) var town: WristTown?
    /// 画面を開いた直後の更新では、移動の演出をしない。
    private(set) var live = false
    private(set) var notificationCode: String?
    private var notificationDate = Date.distantPast
    private var pendingFix: CLLocation?
    private var busy = false
    private var active = false
    private var lastHaptic: Date?
    private var request = 0
    @ObservationIgnored private var timeout: Task<Void, Never>?
    private var newest = Date.distantPast
    private var cutoff = Date.distantPast
    private var lastFix = Date.distantPast
    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = 250
        UNUserNotificationCenter.current().delegate = self
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func scene(active: Bool) {
        self.active = active
        timeout?.cancel()
        if active { refresh() }
        else {
            request += 1
            manager.stopUpdatingLocation()
        }
    }

    func current() {
        notificationCode = nil
        town = nil
        refresh()
    }

    func refresh() {
        guard active else { return }
        manager.stopUpdatingLocation()
        request += 1
        busy = false
        pendingFix = nil
        lastFix = .distantPast
        live = false
        var synced: WristTown?
        if WCSession.default.activationState == .activated,
           let data = WCSession.default.receivedApplicationContext["wrist"] as? Data,
           let snapshot = try? JSONDecoder().decode(WristSnapshot.self, from: data) {
            switch snapshot.reply {
            case .locked:
                cutoff = max(cutoff, snapshot.sent)
                if snapshot.sent > newest {
                    newest = snapshot.sent
                    cache(nil)
                }
            case .ready: cutoff = max(cutoff, snapshot.sent)
            case .town(let value): synced = value
            case .unknown: break
            }
        }
        // 通知から開いた街は固定。それ以外は、確認が終わるまで直近の街を出しておく。
        if notificationCode == nil {
            town = WristTown.known([town, synced, WristCache.read()], since: cutoff, now: .now)
        }
        status = .connecting
        timeout?.cancel()
        timeout = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(15)) } catch { return }
            guard let self else { return }
            if self.status == .connecting { self.status = .offline }
            if self.status == .locating { self.status = .uncertain }
        }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        guard session.isReachable else { status = .offline; return }
        if let notificationCode { send(.notification(notificationCode, notificationDate)) }
        else { send(.access) }
    }

    private func send(_ query: WristQuery) {
        guard let data = try? JSONEncoder().encode(query) else { return }
        request += 1
        busy = true
        let token = request
        let started = Date.now
        WCSession.default.sendMessageData(data) { @Sendable bytes in
            Task { @MainActor in
                guard token == self.request && self.active else { return }
                let reply = try? JSONDecoder().decode(WristReply.self, from: bytes)
                self.busy = false
                self.newest = max(self.newest, started)
                // 途中でiPhoneから最新の街が届いた場合、遅れて返った失敗で消さない。
                if started >= self.newest || self.status != .ready || self.notificationCode != nil {
                    self.consume(reply ?? .unknown)
                }
                if let fix = self.pendingFix {
                    self.pendingFix = nil
                    self.offer(fix)
                }
            }
        } errorHandler: { @Sendable _ in
            Task { @MainActor in
                guard token == self.request else { return }
                self.busy = false
                if started < self.newest && self.status == .ready { return }
                self.status = .offline
                self.manager.stopUpdatingLocation()
            }
        }
    }

    private func consume(_ reply: WristReply) {
        switch reply {
        case .locked:
            request += 1
            cutoff = max(cutoff, .now)
            pendingFix = nil
            busy = false
            status = .locked
            manager.stopUpdatingLocation()
            town = nil
            cache(nil)
        case .ready:
            status = .locating
            locate()
        case .unknown:
            manager.distanceFilter = 100
            if notificationCode != nil || town?.fresh(at: .now) != true { town = nil }
            status = .uncertain
        case .town(let value):
            if notificationCode == nil {
                let now = Date.now
                guard value.fresh(at: now) else { return }
                manager.distanceFilter = 250
                live = status == .ready
                guard value.isNewer(than: town) else {
                    // 表示中の街のほうが新しければ、確認が済んだことだけを反映する。
                    status = .ready
                    return
                }
                if active && status == .ready && WristJourney(from: town, to: value, now: now).canVibrate(last: lastHaptic, now: now),
                   UserDefaults.standard.object(forKey: "watch.borderHaptics") as? Bool ?? true {
                    lastHaptic = now
                    WKInterfaceDevice.current().play(.click)
                }
                cache(value)
            }
            town = value
            status = .ready
        }
    }

    private func cache(_ value: WristTown?) {
        let previous = WristCache.read()
        if let value, !value.isNewer(than: previous) { return }
        if previous == value { return }
        WristCache.write(value)
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func locate() {
        guard active && notificationCode == nil else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            manager.distanceFilter = kCLDistanceFilterNone
            manager.startUpdatingLocation()
        default: status = .denied
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if status == .locating || status == .denied || status == .ready { locate() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let fix = locations.last { offer(fix) }
    }

    private func offer(_ fix: CLLocation) {
        guard active, notificationCode == nil, [.ready, .locating, .uncertain].contains(status),
              (0...30).contains(Date.now.timeIntervalSince(fix.timestamp)), fix.horizontalAccuracy >= 0,
              fix.timestamp.timeIntervalSince(lastFix) >= 5 else { return }
        if busy { pendingFix = fix; return }
        lastFix = fix.timestamp
        send(.position(latitude: fix.coordinate.latitude, longitude: fix.coordinate.longitude,
                       accuracy: fix.horizontalAccuracy, date: fix.timestamp))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: any Error) {
        if status == .locating { status = .uncertain }
    }

    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState,
                             error: Error?) {
        Task { @MainActor in
            if activationState == .activated { self.refresh() } else { self.status = .offline }
        }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        Task { @MainActor in self.refresh() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        if let data = applicationContext["wrist"] as? Data { receive(data) }
    }

    nonisolated func session(_ session: WCSession, didReceiveMessageData messageData: Data) {
        receive(messageData)
    }

    private nonisolated func receive(_ data: Data) {
        guard let snapshot = try? JSONDecoder().decode(WristSnapshot.self, from: data) else { return }
        Task { @MainActor in
            guard snapshot.sent > self.newest else { return }
            self.newest = snapshot.sent
            switch snapshot.reply {
            case .locked:
                self.cutoff = max(self.cutoff, snapshot.sent)
                self.consume(.locked)
            case .town(let value) where value.fresh(at: .now):
                self.cache(value)
                if self.active && self.notificationCode == nil &&
                    [.ready, .locating, .uncertain].contains(self.status) {
                    self.consume(.town(value))
                }
            case .ready:
                // 直近の街がない状態での旅行開始・終了。古い旅行表示を残さず測位し直す。
                self.cutoff = max(self.cutoff, snapshot.sent)
                if self.active && self.notificationCode == nil && self.status == .ready { self.refresh() }
            default: break
            }
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                             withCompletionHandler completionHandler: @escaping @Sendable () -> Void) {
        let date = response.notification.date
        let code = response.notification.request.content.userInfo["wristTown"] as? String
        Task { @MainActor in
            defer { completionHandler() }
            guard let code, WristTown.valid(code) else { return }
            self.notificationDate = date
            self.notificationCode = code
            self.town = nil
            self.refresh()
        }
    }
}

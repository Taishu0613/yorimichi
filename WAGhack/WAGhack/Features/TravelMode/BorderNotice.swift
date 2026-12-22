import Foundation
import Observation
import UIKit
import UserNotifications

struct BorderCrossing {
    private var previous: String?
    private var lastNotice: Date?
    private var lastFix: Date?

    /// 境界を行き来しても基準地点は更新する。抑制中の通過を後から通知しない。
    mutating func observe(_ code: String, at date: Date, enabled: Bool) -> Bool {
        guard code.utf8.count == 2, code.utf8.allSatisfy({ (48...57).contains($0) }),
              let number = Int(code), (1...47).contains(number),
              date > (lastFix ?? .distantPast) else { return false }
        defer { previous = code; lastFix = date }
        guard enabled, let previous, previous != code,
              date.timeIntervalSince(lastNotice ?? .distantPast) >= 120 else { return false }
        lastNotice = date
        return true
    }
}

struct TripArrivals {
    enum Kind { case prefecture, town }
    private var crossing = BorderCrossing()
    private var previous: String?
    private var latest: Date?
    private var seen: [String: Date] = [:]

    mutating func observe(_ code: String, at date: Date, town: Bool, border: Bool) -> Kind? {
        guard code.count == 5, code.utf8.allSatisfy({ (48...57).contains($0) }),
              date > (latest ?? .distantPast) else { return nil }
        let crossed = crossing.observe(String(code.prefix(2)), at: date, enabled: border)
        latest = date
        guard previous != code else { return nil }
        seen = seen.filter { date.timeIntervalSince($0.value) < 120 }
        defer { previous = code; seen[code] = date }
        if crossed { return .prefecture }
        guard previous != nil, town, seen[code] == nil else { return nil }
        return .town
    }
}

@MainActor @Observable
final class BorderNotice {
    static let key = "travel.borderNotice"
    static let townsKey = "travel.townNotice"
    private let center = UNUserNotificationCenter.current()
    private var arrivals = TripArrivals()
    private var delivery = ArrivalDelivery()
    /// 旅行通知の識別子ごとに、最後に知らせた街。初訪問の通知で置き換える対象を探す。
    @ObservationIgnored private var posted: [String: String] = [:]
    @ObservationIgnored weak var firstVisits: NewMunicipalityAlertMonitor?
    private(set) var denied = false
    private(set) var enabled = UserDefaults.standard.object(forKey: key) as? Bool ?? true
    private(set) var townsEnabled = UserDefaults.standard.object(forKey: townsKey) as? Bool ?? true

    func setTownsEnabled(_ value: Bool) {
        townsEnabled = value
        UserDefaults.standard.set(value, forKey: Self.townsKey)
        if value { check(request: true) }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        UserDefaults.standard.set(value, forKey: Self.key)
        if value { check(request: true) }
    }

    func check(request: Bool = false) {
        guard enabled || townsEnabled else { return }
        Task {
            var status = await center.notificationSettings().authorizationStatus
            if (enabled || townsEnabled) && request && status == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound])
                status = await center.notificationSettings().authorizationStatus
            }
            denied = status == .denied
        }
    }

    func reset() {
        arrivals = TripArrivals()
        delivery = ArrivalDelivery()
        posted = [:]
    }

    /// 音は県境と初めての街だけ。初訪問の通知が別に鳴る設定なら、旅行の通知は鳴らさない。
    static func rings(_ kind: TripArrivals.Kind, isRecorded: Bool, firstVisitAlerts: Bool) -> Bool {
        kind == .prefecture || (!isRecorded && !firstVisitAlerts)
    }

    /// 旅行の通知が先に出ていても初訪問は必ず知らせ、同じ街の旅行の通知を片付ける。
    func postFirstVisit(code: String, request: UNNotificationRequest) async throws {
        try await delivery.enqueue(code: code, kind: .firstVisit) { [center] in
            try await center.add(request)
        }.value
        let replaced = posted.filter { $0.value == code }.map(\.key)
        guard !replaced.isEmpty else { return }
        center.removePendingNotificationRequests(withIdentifiers: replaced)
        center.removeDeliveredNotifications(withIdentifiers: replaced)
        for id in replaced { posted[id] = nil }
    }

    func observe(_ place: TravelModeStore.Place) {
        guard let guide = place.guide else { return }
        let background = !denied && UIApplication.shared.applicationState == .background
        guard let kind = arrivals.observe(guide.code, at: place.updatedAt,
                                         town: background && townsEnabled, border: background && enabled) else { return }
        let content = UNMutableNotificationContent()
        switch kind {
        case .prefecture:
            content.title = "ようこそ、\(place.prefecture)へ"
            content.body = "\(place.municipality)に入りました。"
        case .town:
            content.title = "\(place.prefecture)\(place.municipality)に入りました"
            content.body = guide.highlight.isEmpty ? "旅行モードで街の情報を確認できます。" : String(guide.highlight.prefix(60))
        }
        content.threadIdentifier = "travel.border"
        content.userInfo = ["wristTown": guide.code]
        if !guide.isRecorded { content.subtitle = "まだ記録していない街です" }
        let firstVisitAlerts = firstVisits?.mode == .municipality && firstVisits?.status == .active
        if Self.rings(kind, isRecorded: guide.isRecorded, firstVisitAlerts: firstVisitAlerts) {
            content.sound = .default
        }
        let id = kind == .prefecture ? "travel.border" : "travel.town"
        let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
        delivery.enqueue(code: guide.code, kind: .trip) { [center, weak self] in
            self?.posted[id] = guide.code
            try await center.add(request)
        }
    }
}

/// 同じ街の通知が重なったら、先の登録に成功した時だけ後の通知を省く。
/// 初訪問は記録の結果も伝えるため、先に旅行の通知が出ていても省かない。
@MainActor
final class ArrivalDelivery {
    enum Kind { case trip, firstVisit }
    private var recent: [String: (date: Date, kind: Kind, task: Task<Void, Error>)] = [:]

    @discardableResult
    func enqueue(code: String, kind: Kind, now: Date = .now,
                 post: @escaping @MainActor () async throws -> Void) -> Task<Void, Error> {
        recent = recent.filter { now.timeIntervalSince($0.value.date) < 60 }
        let previous = recent[code]
        let task = Task {
            if let previous, case .success = await previous.task.result,
               kind == .trip || previous.kind == .firstVisit { return }
            try await post()
        }
        // 旅行の通知が後から来ても、初訪問を知らせたかどうかの記録は上書きしない。
        if kind == .firstVisit || previous?.kind != .firstVisit { recent[code] = (now, kind, task) }
        return task
    }
}

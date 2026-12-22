import Foundation
import UIKit
import UserNotifications

/// iOSはライブアクティビティを最長8時間で終える。旅行モードも同時に止まるため、黙って途切れないように知らせる。
/// 開始時にも予約しておき、アプリが裏で終了していても届くようにする。
@MainActor
final class TripLimitNotice {
    nonisolated static let identifier = "travel.limit"
    static let explanation = "旅行モードは最長8時間で自動的に終わります。続けるときは、もう一度開始してください。"
    private static let duration: TimeInterval = 8 * 60 * 60
    private static let startKey = "travel.startedAt"

    private let center = UNUserNotificationCenter.current()
    private var scheduling: Task<Void, Never>?

    var startedAt: Date? { UserDefaults.standard.object(forKey: Self.startKey) as? Date }

    /// 終了と削除は別の状態で届く。順序が前後しても、8時間に達していれば時間制限として扱う。
    static func isLimit(systemEnded: Bool, startedAt: Date?, now: Date) -> Bool {
        systemEnded || startedAt.map { now.timeIntervalSince($0) >= duration - 60 } == true
    }

    /// 翌朝などに通知を開いただけで、位置情報の利用が始まらないようにする。
    static func resumes(deliveredAt: Date, now: Date) -> Bool {
        now.timeIntervalSince(deliveredAt) <= 30 * 60
    }

    func begin(requestsPermission: Bool) {
        cancel()
        center.removeDeliveredNotifications(withIdentifiers: [Self.identifier])
        UserDefaults.standard.set(Date.now, forKey: Self.startKey)
        // アプリが動いていれば終了を受け取った時点で知らせるので、予約は1分遅らせる。
        let deadline = Date.now.addingTimeInterval(Self.duration + 60)
        scheduling = Task { [center] in
            if requestsPermission { _ = try? await center.requestAuthorization(options: [.alert, .sound]) }
            guard !Task.isCancelled else { return }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, deadline.timeIntervalSinceNow), repeats: false)
            try? await center.add(Self.request(trigger: trigger))
            if Task.isCancelled { center.removePendingNotificationRequests(withIdentifiers: [Self.identifier]) }
        }
    }

    func cancel() {
        scheduling?.cancel()
        scheduling = nil
        UserDefaults.standard.removeObject(forKey: Self.startKey)
        center.removePendingNotificationRequests(withIdentifiers: [Self.identifier])
    }

    func post() {
        // 測位を止めた直後にアプリが休止しても、登録だけは終える。
        let work = UIApplication.shared.beginBackgroundTask(withName: "TripLimitNotice")
        Task { [center] in
            try? await center.add(Self.request(trigger: nil))
            if work != .invalid { UIApplication.shared.endBackgroundTask(work) }
        }
    }

    private static func request(trigger: UNNotificationTrigger?) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "旅行モードが終了しました"
        content.body = "旅行モードは最長8時間で自動的に終わります。30分以内にこの通知をタップすると、そのまま続けられます。"
        content.sound = .default
        content.threadIdentifier = "travel.border"
        return UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
    }
}

import CoreLocation
import Foundation

/// 境界付近の連続した測位は画面専用。記録と通知の判定には使わない。
struct TravelBoundaryPolicy {
    private var candidate: (code: String, first: CLLocation)?
    private var lastSwitch: Date?
    private var lastBurst: Date?

    mutating func beginBurst(at now: Date) -> Bool {
        guard now.timeIntervalSince(lastBurst ?? .distantPast) >= 60 else { return false }
        lastBurst = now
        return true
    }

    mutating func displayCode(for result: TravelBoundaryResult, fix: CLLocation, current: String?) -> String? {
        switch result {
        case .inside(let code):
            candidate = nil
            return code
        case .uncertain, .unavailable:
            candidate = nil
            return nil
        case .near(let code):
            guard (0...80).contains(fix.horizontalAccuracy) else {
                candidate = nil
                return nil
            }
            guard let previous = candidate, previous.code == code,
                  fix.timestamp.timeIntervalSince(previous.first.timestamp) <= 20 else {
                candidate = (code, fix)
                return nil
            }
            // 停車中の位置の揺れ、同時刻の再送、短時間の往復を避ける。
            guard fix.timestamp.timeIntervalSince(previous.first.timestamp) >= 1,
                  fix.distance(from: previous.first) >= 15,
                  fix.timestamp.timeIntervalSince(lastSwitch ?? .distantPast) >= 12 else { return nil }
            candidate = nil
            if code != current { lastSwitch = fix.timestamp }
            return code
        }
    }
}

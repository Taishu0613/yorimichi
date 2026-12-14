import Foundation

/// 住所検索と高速追跡の制御だけを間引く。間の位置で飛行判定の速度推定用の基準点を上書きしない。
struct AlertCheckPolicy {
    private var lastFullCheck: Date?
    private var lastPrecisionRequest: Date?

    mutating func begin(at now: Date, tracking: Bool) -> Bool {
        if tracking, let lastFullCheck,
           (0..<HighSpeedTrackingPolicy.checkInterval).contains(now.timeIntervalSince(lastFullCheck)) {
            return false
        }
        lastFullCheck = now
        return true
    }

    mutating func allowPrecision(at now: Date, tracking: Bool) -> Bool {
        guard !tracking else { return false }
        if let lastPrecisionRequest, (0..<60).contains(now.timeIntervalSince(lastPrecisionRequest)) { return false }
        lastPrecisionRequest = now
        return true
    }
}

/// 粗い位置で通知した後、同じ町の新しい測位で一度だけ保存を再判定する。座標は保持しない。
struct AlertRecordRetry {
    let code: String
    let timestamp: Date

    func accepts(code: String, timestamp: Date) -> Bool {
        let age = timestamp.timeIntervalSince(self.timestamp)
        return self.code == code && age > 0 && age <= 120
    }
}

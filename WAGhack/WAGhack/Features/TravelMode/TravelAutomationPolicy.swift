import Foundation

struct TravelAutomationPolicy: Codable, Equatable {
    private static let journeyGap: TimeInterval = 30 * 60
    /// 旅行モードの自動開始の速さ。時速80km。普段の車移動では始めないよう、位置を追い始める速さ(`HighSpeedTrackingPolicy`)より高い。
    static let minimumSpeed = 80 / 3.6

    var lastFast: Date?
    var suppressed = false
    var offeredAt: Date?
    var manualID: String?
    var automaticID: String?
    // 停止操作を高速移動の観測として扱うと、停止だけで開始条件を満たしてしまう。
    var suppressedAt: Date?

    mutating func observe(speed: Double, at date: Date) {
        // 次の高速移動を記録する前に、前の旅が終わったかを確認する。
        let previous = max(lastFast ?? .distantPast, suppressedAt ?? .distantPast)
        guard date >= previous else { return }
        if date.timeIntervalSince(previous) >= Self.journeyGap {
            suppressed = false
            suppressedAt = nil
            offeredAt = nil
        }
        guard speed.isFinite, speed >= Self.minimumSpeed else { return }
        lastFast = date
    }

    func eligible(at date: Date, powered: Bool, requiresPower: Bool) -> Bool {
        guard !suppressed, let lastFast, powered || !requiresPower else { return false }
        return (0...120).contains(date.timeIntervalSince(lastFast))
    }

    func shouldEnd(id: String, at date: Date) -> Bool {
        guard automaticID == id, let lastFast else { return false }
        return date.timeIntervalSince(lastFast) >= Self.journeyGap
    }

    mutating func finish(expired: Bool, at date: Date) {
        if expired {
            self = Self()
        } else {
            suppress(at: date)
        }
    }

    mutating func suppress(at date: Date) {
        manualID = nil
        suppressed = true
        suppressedAt = date
        offeredAt = nil
        automaticID = nil
    }

    /// 開始・停止・提案は直ちに保存する。高速移動だけの更新は保存済みの値と比べて間引き、
    /// 実行中の判定には常に最新の測定時刻を使う。
    func shouldPersist(comparedTo saved: Self) -> Bool {
        var previous = saved
        previous.lastFast = lastFast
        guard previous == self else { return true }
        guard let lastFast, let savedDate = saved.lastFast else { return lastFast != saved.lastFast }
        return abs(lastFast.timeIntervalSince(savedDate)) >= 10
    }
}

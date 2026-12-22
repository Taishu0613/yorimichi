import Foundation

nonisolated struct WristTown: Codable, Equatable, Sendable {
    let code: String
    var prefectureCode: String { String(code.prefix(2)) }
    let prefecture: String
    let municipality: String
    let isRecorded: Bool
    let highlight: String
    let legend: String?
    let updatedAt: Date
    var facts: WristFacts?

    func isNewer(than previous: WristTown?) -> Bool {
        guard let previous else { return true }
        if updatedAt != previous.updatedAt { return updatedAt > previous.updatedAt }
        return (facts?.generated ?? updatedAt) >= (previous.facts?.generated ?? previous.updatedAt)
    }

    /// 確認が終わるまで先に見せる街。5分以内のものに限り、iPhoneがロックや旅行の切替を伝えた後の古い内容は使わない。
    static func known(_ candidates: [WristTown?], since cutoff: Date, now: Date) -> WristTown? {
        candidates.compactMap { $0 }
            .filter { $0.fresh(at: now) && ($0.facts?.generated ?? $0.updatedAt) >= cutoff }
            .reduce(nil) { best, next in next.isNewer(than: best) ? next : best }
    }

    static func valid(_ code: String) -> Bool {
        code.utf8.count == 5 && code.utf8.allSatisfy { (48...57).contains($0) }
    }

    func fresh(at now: Date) -> Bool {
        (0..<300).contains(now.timeIntervalSince(updatedAt))
    }
}

nonisolated enum WristQuery: Codable, Sendable {
    case access
    case notification(String, Date)
    case position(latitude: Double, longitude: Double, accuracy: Double, date: Date)
}

nonisolated enum WristReply: Codable, Sendable {
    case locked
    case ready
    case unknown
    case town(WristTown)

    var encoded: Data { (try? JSONEncoder().encode(self)) ?? Data() }
}

nonisolated struct WristSnapshot: Codable, Sendable {
    let sent: Date
    let reply: WristReply
}

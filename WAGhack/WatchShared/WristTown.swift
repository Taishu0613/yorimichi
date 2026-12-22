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

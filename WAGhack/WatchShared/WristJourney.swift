import Foundation

nonisolated struct WristFacts: Codable, Equatable, Sendable {
    struct Spot: Codable, Equatable, Sendable {
        let name: String
        let action: String?
    }

    let visited: Int
    let total: Int
    let firstVisit: Date?
    let visits: Int?
    let spots: [Spot]
    let trip: String?
    let generated: Date

    var fraction: Double {
        total > 0 ? min(1, max(0, Double(visited) / Double(total))) : 0
    }
}

nonisolated struct WristJourney: Equatable, Sendable {
    enum Event: Equatable { case none, entered, discovered, recorded }
    private(set) var event = Event.none
    private(set) var crossed = false

    // 画面を開いた直後、接続復帰、過去の通知、別の旅行では移動の演出をしない。
    init(from old: WristTown?, to next: WristTown, now: Date) {
        guard let old, let trip = next.facts?.trip, old.facts?.trip == trip,
              old.fresh(at: now), next.fresh(at: now),
              next.updatedAt >= old.updatedAt else { return }
        let moved = old.code != next.code
        crossed = moved && old.prefectureCode != next.prefectureCode
        let newRecord = next.facts?.firstVisit.map { (0...30).contains(now.timeIntervalSince($0)) } == true
        if next.isRecorded && (moved ? newRecord : !old.isRecorded && newRecord) {
            event = .recorded
        } else if moved {
            event = next.isRecorded ? .entered : .discovered
        }
    }

    func canVibrate(last: Date?, now: Date) -> Bool {
        crossed && now.timeIntervalSince(last ?? .distantPast) >= 120
    }
}

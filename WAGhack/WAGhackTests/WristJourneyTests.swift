import Foundation
import Testing
@testable import WAGhack

struct WristJourneyTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func sample(_ code: String, trip: String? = "A", recorded: Bool = false,
                        age: Double = 0, first: Double? = nil) -> WristTown {
        let date = now.addingTimeInterval(-age)
        return WristTown(code: code, prefecture: "県", municipality: "街", isRecorded: recorded,
                         highlight: "", legend: nil, updatedAt: date,
                         facts: .init(visited: 2, total: 8, firstVisit: first.map { now.addingTimeInterval(-$0) },
                                      visits: recorded ? 1 : nil, spots: [], trip: trip, generated: date))
    }

    @Test func 通常と別の旅行と古い位置では演出しない() {
        let destination = sample("14103")
        let cases: [WristTown?] = [nil, sample("13101", trip: nil), sample("13101", trip: "B"), sample("13101", age: 301)]
        for old in cases {
            let event = WristJourney(from: old, to: destination, now: now)
            #expect(!event.crossed)
            #expect(event.event == .none)
        }
        #expect(WristJourney(from: destination, to: sample("13101", trip: nil), now: now).event == .none)
    }

    @Test func 市境と県境で振動を分ける() {
        let old = sample("14103", age: 2)
        let same = WristJourney(from: old, to: sample("14104"), now: now)
        #expect(same.event == .discovered)
        #expect(!same.crossed)
        let next = WristJourney(from: old, to: sample("13101", recorded: true), now: now)
        #expect(next.event == .entered)
        #expect(next.canVibrate(last: nil, now: now))
        #expect(!next.canVibrate(last: now.addingTimeInterval(-119), now: now))
        #expect(next.canVibrate(last: now.addingTimeInterval(-120), now: now))
    }

    @Test func 初回記録時だけ祝う() throws {
        let before = sample("14103", age: 3)
        let after = sample("14103", recorded: true, first: 1)
        #expect(WristJourney(from: before, to: after, now: now).event == .recorded)
        #expect(WristJourney(from: after, to: after, now: now).event == .none)
        #expect(WristJourney(from: before, to: sample("14103", recorded: true, first: 3600), now: now).event == .none)
        #expect(!before.isNewer(than: after))
        #expect(after.facts?.fraction == 0.25)
        let data = try JSONEncoder().encode(after)
        #expect(try JSONDecoder().decode(WristTown.self, from: data) == after)
    }
}

import Foundation
import Testing
@testable import WAGhack

@MainActor
struct TripArrivalsTests {
    @Test func 街が変わったら一度だけ通知し同じ街への揺り戻しを抑える() {
        var trip = TripArrivals()
        let start = Date.now
        func enter(_ code: String, _ seconds: Double) -> TripArrivals.Kind? {
            trip.observe(code, at: start + seconds, town: true, border: true)
        }
        #expect(enter("13101", 0) == nil)
        #expect(enter("13101", 1) == nil)
        #expect(enter("13102", 2) == .town)
        #expect(enter("13101", 3) == nil)
        #expect(enter("13102", 4) == nil)
        #expect(enter("14103", 30) == .prefecture)
        #expect(enter("14104", 20) == nil)
        #expect(enter("14104", 40) == .town)
        #expect(enter("13101", 180) == .prefecture)
    }

    @Test func 設定と前面の通過履歴を尊重する() {
        var trip = TripArrivals()
        let start = Date.now
        let a = trip.observe("13101", at: start, town: false, border: false)
        let b = trip.observe("13102", at: start + 20, town: false, border: false)
        let c = trip.observe("13102", at: start + 60, town: true, border: true)
        let d = trip.observe("13103", at: start + 70, town: false, border: true)
        let e = trip.observe("14103", at: start + 120, town: true, border: false)
        #expect(a == nil && b == nil && c == nil && d == nil)
        #expect(e == .town)
    }
}

extension TripArrivalsTests {
    @Test func 通知登録の失敗時だけ次の通知を送る() async throws {
        let delivery = ArrivalDelivery()
        var count = 0
        delivery.enqueue(code: "13101") { throw CocoaError(.fileReadUnknown) }
        let retry = delivery.enqueue(code: "13101") { count += 1 }
        let duplicate = delivery.enqueue(code: "13101") { count += 1 }
        try await retry.value
        try await duplicate.value
        #expect(count == 1)
        try await delivery.enqueue(code: "13102") { count += 1 }.value
        #expect(count == 2)
    }
}

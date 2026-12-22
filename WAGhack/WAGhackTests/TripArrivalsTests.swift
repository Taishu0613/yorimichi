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
        delivery.enqueue(code: "13101", kind: .trip) { throw CocoaError(.fileReadUnknown) }
        let retry = delivery.enqueue(code: "13101", kind: .trip) { count += 1 }
        let duplicate = delivery.enqueue(code: "13101", kind: .trip) { count += 1 }
        try await retry.value
        try await duplicate.value
        #expect(count == 1)
        try await delivery.enqueue(code: "13102", kind: .trip) { count += 1 }.value
        #expect(count == 2)
    }

    @Test func 旅行の通知が先でも初訪問は省かず逆順の旅行通知は省く() async throws {
        let delivery = ArrivalDelivery()
        var posts: [String] = []
        delivery.enqueue(code: "13101", kind: .trip) { posts.append("trip") }
        try await delivery.enqueue(code: "13101", kind: .firstVisit) { posts.append("first") }.value
        try await delivery.enqueue(code: "13101", kind: .trip) { posts.append("trip") }.value
        try await delivery.enqueue(code: "13101", kind: .firstVisit) { posts.append("first") }.value
        #expect(posts == ["trip", "first"])
    }

    @Test func 音は県境と初めての街だけ鳴らし初訪問の通知とは重ねない() {
        #expect(BorderNotice.rings(.prefecture, isRecorded: true, firstVisitAlerts: true))
        #expect(!BorderNotice.rings(.town, isRecorded: true, firstVisitAlerts: false))
        #expect(BorderNotice.rings(.town, isRecorded: false, firstVisitAlerts: false))
        #expect(!BorderNotice.rings(.town, isRecorded: false, firstVisitAlerts: true))
    }

    @Test func 時間制限で終わった時だけ知らせロック画面で消した時は知らせない() {
        let now = Date.now
        #expect(TripLimitNotice.isLimit(systemEnded: true, startedAt: nil, now: now))
        #expect(TripLimitNotice.isLimit(systemEnded: false, startedAt: now - 8 * 3600, now: now))
        #expect(!TripLimitNotice.isLimit(systemEnded: false, startedAt: now - 3600, now: now))
        #expect(!TripLimitNotice.isLimit(systemEnded: false, startedAt: nil, now: now))
        #expect(TripLimitNotice.resumes(deliveredAt: now - 1800, now: now))
        #expect(!TripLimitNotice.resumes(deliveredAt: now - 1801, now: now))
    }
}

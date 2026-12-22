import Foundation
import Testing
@testable import WAGhack

struct WristTests {
    @Test func 町の返信は先頭ゼロと読み物を保ち座標を含めない() throws {
        let value = WristTown(code: "01101", prefecture: "北海道", municipality: "札幌市中央区",
                              isRecorded: true, highlight: "時計台", legend: nil, updatedAt: .now)
        let data = WristReply.town(value).encoded
        guard case let .town(actual) = try JSONDecoder().decode(WristReply.self, from: data) else {
            Issue.record("街の返信が必要"); return
        }
        #expect(value == actual)
        #expect(actual.prefectureCode == "01")
        #expect(!String(decoding: data, as: UTF8.self).contains("latitude"))
        #expect(!String(decoding: data, as: UTF8.self).contains("longitude"))
        #expect(value.fresh(at: value.updatedAt.addingTimeInterval(299)))
        #expect(!value.fresh(at: value.updatedAt.addingTimeInterval(300)))
        #expect(!value.fresh(at: value.updatedAt.addingTimeInterval(-1)))
    }

    @Test func 通知時の街と日時を維持する() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let data = try JSONEncoder().encode(WristQuery.notification("14103", date))
        guard case let .notification(code, time) = try JSONDecoder().decode(WristQuery.self, from: data) else {
            Issue.record("通知を復元できない"); return
        }
        #expect(code == "14103")
        #expect(time == date)
        #expect(WristTown.valid(code))
        #expect(!WristTown.valid("１２３４５"))
        #expect(!WristTown.valid("14"))
        #expect(!WristTown.valid("1410a"))
    }

    @Test func 確認中は直近の街を見せロックや旅行切替より前の内容は使わない() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func town(_ code: String, _ age: Double) -> WristTown {
            WristTown(code: code, prefecture: "東京都", municipality: code, isRecorded: false,
                      highlight: "", legend: nil, updatedAt: now - age)
        }
        let old = town("13101", 200)
        let recent = town("13102", 60)
        #expect(WristTown.known([old, nil, recent], since: .distantPast, now: now)?.code == "13102")
        #expect(WristTown.known([recent, old], since: .distantPast, now: now)?.code == "13102")
        #expect(WristTown.known([town("13103", 301)], since: .distantPast, now: now) == nil)
        #expect(WristTown.known([old, recent], since: now - 30, now: now) == nil)
    }

    @Test func 未購入時の同期は街を含めない() throws {
        let data = try JSONEncoder().encode(WristSnapshot(sent: .now, reply: .locked))
        let snapshot = try JSONDecoder().decode(WristSnapshot.self, from: data)
        guard case .locked = snapshot.reply else { Issue.record("ロック状態が必要"); return }
        #expect(!String(decoding: data, as: UTF8.self).contains("municipality"))
    }
}

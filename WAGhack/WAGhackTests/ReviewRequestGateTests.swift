import Foundation
import Testing
@testable import WAGhack

@MainActor
struct ReviewRequestGateTests {
    private func makeDefaults() throws -> (UserDefaults, String) {
        let name = "ReviewRequestGateTests-\(UUID().uuidString)"
        return (try #require(UserDefaults(suiteName: name)), name)
    }

    @Test func 区切りの後に5市区町村以上なら案内が終わるまで待ち2週間は繰り返さない() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let gate = ReviewRequestGate(userDefaults: defaults, now: start)
        gate.momentDidFinish(.firstVisit, visitedMunicipalityCount: 4, now: start)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false, now: start) == .idle)
        gate.momentDidFinish(.firstVisit, visitedMunicipalityCount: 5, now: start)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: true, now: start) == .waiting)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false, now: start) == .ready)
        var calls = 0
        gate.requestIfPending(now: start) { calls += 1 }
        gate.requestIfPending(now: start) { calls += 1 }
        #expect(calls == 1)

        let relaunched = ReviewRequestGate(userDefaults: defaults, now: start)
        relaunched.momentDidFinish(.badge, visitedMunicipalityCount: 30, now: start.addingTimeInterval(13 * 86_400))
        #expect(!relaunched.isPending)
        relaunched.momentDidFinish(.badge, visitedMunicipalityCount: 30, now: start.addingTimeInterval(14 * 86_400))
        #expect(relaunched.isPending)
    }

    @Test func 旧版で依頼済みなら更新後に開いた日から2週間あける() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "reviewRequest.asked")
        let updatedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let gate = ReviewRequestGate(userDefaults: defaults, now: updatedAt)
        gate.momentDidFinish(.firstVisit, visitedMunicipalityCount: 10, now: updatedAt.addingTimeInterval(86_400))
        #expect(!gate.isPending)
        gate.momentDidFinish(.firstVisit, visitedMunicipalityCount: 10, now: updatedAt.addingTimeInterval(15 * 86_400))
        #expect(gate.isPending)
    }

    @Test func お祝いの後に別の画面へ進んだら次の区切りまで依頼しない() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = ReviewRequestGate(userDefaults: defaults)
        gate.momentDidFinish(.firstVisit, visitedMunicipalityCount: 5)
        #expect(gate.phase(isAvailable: false, hasAnnouncement: true) == .cancel)
        gate.cancel()
        gate.requestIfPending { Issue.record("中断後に依頼された") }
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false) == .idle)
        let relaunched = ReviewRequestGate(userDefaults: defaults)
        relaunched.momentDidFinish(.firstVisit, visitedMunicipalityCount: 6)
        #expect(relaunched.isPending)
    }

    @Test func シェアの後はシートを閉じて地図に戻るまで少しだけ待つ() throws {
        let (defaults, name) = try makeDefaults()
        defer { defaults.removePersistentDomain(forName: name) }
        let sharedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let gate = ReviewRequestGate(userDefaults: defaults, now: sharedAt)
        gate.momentDidFinish(.share, visitedMunicipalityCount: 5, now: sharedAt)
        #expect(gate.phase(isAvailable: false, hasAnnouncement: false, now: sharedAt.addingTimeInterval(60)) == .waiting)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false, now: sharedAt.addingTimeInterval(60)) == .ready)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false, now: sharedAt.addingTimeInterval(6 * 60)) == .cancel)
    }

    @Test func 星だけで評価できるよう記入フォームを指定せず商品ページを開く() {
        #expect(ReviewRequestGate.ratingURL.absoluteString == "https://apps.apple.com/jp/app/id6805073599")
    }
}

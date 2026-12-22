import Foundation
import Testing
@testable import WAGhack

@MainActor
struct ReviewRequestGateTests {
    @Test func お祝い後に5市区町村以上なら案内が終わるまで待ち一度だけ依頼する() throws {
        let name = "ReviewRequestGateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = ReviewRequestGate(userDefaults: defaults)
        gate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 4)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false) == .idle)
        gate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 5)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: true) == .waiting)
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false) == .ready)
        var calls = 0
        gate.requestIfPending { calls += 1 }
        gate.requestIfPending { calls += 1 }
        #expect(calls == 1)
        let relaunched = ReviewRequestGate(userDefaults: defaults)
        relaunched.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 30)
        #expect(!relaunched.isPending)
    }

    @Test func 中断したら次の初訪問まで依頼せず再起動後も機会を残す() throws {
        let name = "ReviewRequestGateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = ReviewRequestGate(userDefaults: defaults)
        gate.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 5)
        #expect(gate.phase(isAvailable: false, hasAnnouncement: true) == .cancel)
        gate.cancel()
        gate.requestIfPending { Issue.record("中断後に依頼された") }
        #expect(gate.phase(isAvailable: true, hasAnnouncement: false) == .idle)
        let relaunched = ReviewRequestGate(userDefaults: defaults)
        relaunched.firstVisitCelebrationDidFinish(visitedMunicipalityCount: 6)
        #expect(relaunched.isPending)
    }

    @Test func 星だけで評価できるよう記入フォームを指定せず商品ページを開く() {
        #expect(ReviewRequestGate.ratingURL.absoluteString == "https://apps.apple.com/jp/app/id6805073599")
    }
}

import Foundation
import Testing
@testable import WAGhack

@MainActor
struct TravelAutomationPolicyTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private let fast = HighSpeedTrackingPolicy.minimumSpeed

    @Test func 高速判定は閾値以上で直近二分以内かつ電源条件を満たす場合だけ() {
        var policy = TravelAutomationPolicy()
        policy.observe(speed: fast - 0.1, at: start)
        #expect(policy.lastFast == nil)
        policy.observe(speed: fast, at: start)
        policy.offeredAt = start
        #expect(policy.eligible(at: start, powered: false, requiresPower: false))
        #expect(!policy.eligible(at: start, powered: false, requiresPower: true))
        #expect(policy.eligible(at: start + 120, powered: true, requiresPower: true))
        #expect(!policy.eligible(at: start + 121, powered: true, requiresPower: false))
        #expect(!policy.eligible(at: start - 1, powered: true, requiresPower: false))
    }

    @Test func 最後の高速から三十分で自動開始分だけ終了し再提案できる() {
        var policy = TravelAutomationPolicy(lastFast: start, offeredAt: start, automaticID: "auto")
        policy.observe(speed: 0, at: start + 1799)
        #expect(policy.offeredAt == start)
        #expect(!policy.shouldEnd(id: "auto", at: start + 1799))
        policy.observe(speed: 0, at: start + 1800)
        #expect(policy.offeredAt == nil)
        #expect(policy.shouldEnd(id: "auto", at: start + 1800))
        #expect(!policy.shouldEnd(id: "manual", at: start + 1800))
        policy.finish(expired: true, at: start + 1800)
        #expect(policy.automaticID == nil)
        policy.observe(speed: fast, at: start + 1810)
        #expect(policy.eligible(at: start + 1810, powered: true, requiresPower: true))
    }

    @Test func 手動停止から三十分は再開せず高速が続けば抑制を延長する() throws {
        var policy = TravelAutomationPolicy(lastFast: start, offeredAt: start, automaticID: "auto")
        policy.finish(expired: false, at: start + 1000)
        #expect(policy.offeredAt == nil)
        #expect(policy.automaticID == nil)
        let data = try JSONEncoder().encode(policy)
        policy = try JSONDecoder().decode(TravelAutomationPolicy.self, from: data)
        policy.observe(speed: fast, at: start + 2799)
        #expect(!policy.eligible(at: start + 2799, powered: true, requiresPower: false))
        policy.observe(speed: fast, at: start + 3000)
        #expect(policy.suppressed)
        policy.observe(speed: fast, at: start + 4800)
        #expect(policy.eligible(at: start + 4800, powered: true, requiresPower: false))
    }

    @Test func 高速時刻のみの保存を間引き停止は即座に保存する() {
        let saved = TravelAutomationPolicy(lastFast: start)
        var policy = saved
        policy.observe(speed: fast, at: start + 9)
        policy.observe(speed: fast, at: start + 2)
        #expect(policy.lastFast == start + 9)
        #expect(!policy.shouldPersist(comparedTo: saved))
        policy.observe(speed: fast, at: start + 10)
        #expect(policy.shouldPersist(comparedTo: saved))
        policy.suppress(at: start + 11)
        #expect(policy.shouldPersist(comparedTo: TravelAutomationPolicy(lastFast: start + 10)))
    }
}

import Foundation
import Testing
@testable import WAGhack

struct AlertCheckPolicyTests {
    @Test func 高速移動中は端末内判定だけを増やし通信の間隔を保つ() {
        var policy = AlertCheckPolicy()
        let first = Date.now
        let full = (0..<197).filter { i in
            policy.begin(at: first.addingTimeInterval(Double(i * 60) / 9), tracking: true)
        }
        #expect(full.count == 22)
        let highSpeed = policy.allowPrecision(at: first, tracking: true)
        let requested = policy.allowPrecision(at: first, tracking: false)
        let tooSoon = policy.allowPrecision(at: first.addingTimeInterval(59), tracking: false)
        let ready = policy.allowPrecision(at: first.addingTimeInterval(60), tracking: false)
        #expect(!highSpeed)
        #expect(requested)
        #expect(!tooSoon)
        #expect(ready)
    }

    @Test func 通知後の再判定は同じ町で新しい位置だけ() {
        let t = Date.now
        let retry = AlertRecordRetry(code: "13101", timestamp: t)
        #expect(!retry.accepts(code: "13101", timestamp: t))
        #expect(retry.accepts(code: "13101", timestamp: t.addingTimeInterval(60)))
        #expect(!retry.accepts(code: "13102", timestamp: t.addingTimeInterval(60)))
        #expect(!retry.accepts(code: "13101", timestamp: t.addingTimeInterval(121)))
    }
}

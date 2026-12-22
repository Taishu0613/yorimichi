import Foundation
import Testing
@testable import WAGhack

struct BorderTests {
    @Test func 初回と同じ県には通知せず県境の往復も抑える() {
        let start = Date.now
        var crossing = BorderCrossing()
        let notice8 = crossing.observe("14", at: start, enabled: true)
        #expect(!notice8)
        let notice9 = crossing.observe("14", at: start + 5, enabled: true)
        #expect(!notice9)
        let notice10 = crossing.observe("13", at: start + 10, enabled: true)
        #expect(notice10)
        let notice11 = crossing.observe("14", at: start + 11, enabled: true)
        #expect(!notice11)
        let notice12 = crossing.observe("14", at: start + 140, enabled: true)
        #expect(!notice12)
        let notice13 = crossing.observe("22", at: start + 141, enabled: true)
        #expect(notice13)
    }

    @Test func 無効中の通過を後から通知せず過去の測位も無視する() {
        let start = Date.now
        var crossing = BorderCrossing()
        let notice19 = crossing.observe("14", at: start, enabled: false)
        #expect(!notice19)
        let notice20 = crossing.observe("13", at: start + 1, enabled: false)
        #expect(!notice20)
        let notice21 = crossing.observe("14", at: start, enabled: true)
        #expect(!notice21)
        let notice22 = crossing.observe("00", at: start + 2, enabled: true)
        #expect(!notice22)
        let notice23 = crossing.observe("13", at: start + 3, enabled: true)
        #expect(!notice23)
        let notice24 = crossing.observe("01", at: start + 4, enabled: true)
        #expect(notice24)
    }
}

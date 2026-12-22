import Foundation
import Testing
@testable import WAGhack

@MainActor
struct TripCueTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func place(_ code: String, _ seconds: TimeInterval) -> TravelAttributes.ContentState {
        .init(prefectureCode: String(code.prefix(2)), prefecture: "", municipality: code,
              updatedAt: start + seconds,
              guide: .init(code: code, isRecorded: false, percentage: "", highlight: "", legend: nil))
    }

    @Test func 暫定表示では直前の街を動かさず確定時に一度だけ県境を優先する() {
        var policy = TripCuePolicy()
        let first = policy.observe(place("13101", 0), confirmed: true, now: start)
        let near = policy.observe(place("14103", 2), confirmed: false, now: start + 2)
        let crossed = policy.observe(place("14103", 5), confirmed: true, now: start + 5)
        let same = policy.observe(place("14103", 6), confirmed: true, now: start + 6)
        let back = policy.observe(place("13101", 7), confirmed: true, now: start + 7)
        #expect(first == nil && near == nil && same == nil && back == nil)
        #expect(crossed?.kind == .prefecture)
        #expect(crossed?.code == "14103")
        #expect(crossed?.previous.guide?.code == "13101")
    }

    @Test func 復帰前と遅延の測位は基準だけ進めて順序逆転は無視する() {
        var policy = TripCuePolicy()
        _ = policy.observe(place("13101", 0), confirmed: true, now: start)
        policy.resumed(at: start + 10)
        let resumed = policy.observe(place("13102", 8), confirmed: true, now: start + 11)
        let stale = policy.observe(place("13103", 12), confirmed: true, now: start + 40)
        let older = policy.observe(place("13104", 11), confirmed: true, now: start + 40)
        let current = policy.observe(place("13104", 41), confirmed: true, now: start + 41)
        #expect(resumed == nil && stale == nil && older == nil)
        #expect(current?.kind == .town)
        #expect(current?.previous.guide?.code == "13103")
    }

    @Test func 保存結果を次の標識に引き継ぎ同じ街への往復を抑える() {
        var policy = TripCuePolicy()
        var saved = place("13101", 0)
        _ = policy.observe(saved, confirmed: true, now: start)
        saved.guide = .init(code: "13101", isRecorded: true, percentage: "1%", highlight: "", legend: nil)
        policy.refresh(saved)
        let next = policy.observe(place("13102", 1), confirmed: true, now: start + 1)
        #expect(next?.previous.guide?.isRecorded == true)
        #expect(next?.kind == .town)
        let back = policy.observe(place("13101", 2), confirmed: true, now: start + 2)
        #expect(back == nil)
        let later = policy.observe(place("13102", 130), confirmed: true, now: start + 130)
        #expect(later?.kind == .town)
    }

    @Test func 地図の標識で全都道府県の強調データを参照できる() {
        for number in 1...47 {
            let name = String(format: "TravelHighlight%02d", number)
            #expect(Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Highlights") != nil)
        }
    }
}

import Foundation
import Testing
@testable import WAGhack

@MainActor
struct TravelSignTests {
    typealias State = TravelAttributes.ContentState

    @Test func 旧版は高速道路風で引き継ぎ変更後も測位時刻を保つ() throws {
        let old = Data(#"{"prefectureCode":"13","prefecture":"東京都","municipality":"千代田区","updatedAt":100}"#.utf8)
        var state = try JSONDecoder().decode(State.self, from: old)
        #expect(state.signStyle == .road)
        state.signStyle = .station
        let decoded = try JSONDecoder().decode(State.self, from: JSONEncoder().encode(state))
        #expect(decoded.signStyle == .station)
        #expect(decoded.updatedAt == Date(timeIntervalSinceReferenceDate: 100))
    }

    @Test func よりみちデザインも保存と復元ができる() throws {
        var state = State(prefectureCode: "14", prefecture: "神奈川県", municipality: "鎌倉市", updatedAt: .now)
        state.signStyle = .yorimichi
        let decoded = try JSONDecoder().decode(State.self, from: JSONEncoder().encode(state))
        #expect(decoded.signStyle == .yorimichi && decoded.stationTint == nil && decoded.islandTint != nil)
    }

    @Test func 駅名標と読み物の選択は別に扱う() throws {
        var state = State(prefectureCode: "13", prefecture: "東京都", municipality: "中央区", updatedAt: .now,
                          guide: .init(code: "13102", isRecorded: true, percentage: "50%", highlight: "街", legend: "伝説"))
        state.signStyle = .station
        let toggled = state.toggleLegend(for: "13102")
        #expect(toggled && state.signStyle == .station)
        var next = State(prefectureCode: "13", prefecture: "東京都", municipality: "千代田区", updatedAt: .now,
                         guide: .init(code: "13101", isRecorded: false, percentage: "50%", highlight: "公園", legend: "話"),
                         townKana: TravelModeStore.hiragana("ﾁﾖﾀﾞｸ"))
        next.keepSelection(from: state)
        #expect(next.signStyle == .station)
        #expect(next.guide?.showsLegend == false)
        #expect(next.townKana == "ちよだく")
        #expect(TravelModeStore.hiragana(" ") == nil)
        #expect(try JSONEncoder().encode(next).count < 4096)
    }
}

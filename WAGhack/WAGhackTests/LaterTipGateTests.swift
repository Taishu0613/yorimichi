import Foundation
import Testing
@testable import WAGhack

@MainActor
struct LaterTipGateTests {
    private let day1 = Date(timeIntervalSince1970: 1_800_000_000)
    private var day2: Date { day1.addingTimeInterval(24 * 60 * 60) }
    private var day3: Date { day1.addingTimeInterval(2 * 24 * 60 * 60) }

    @Test func 二日目以降で三つ記録してから一日一つだけ出す() throws {
        let name = "LaterTipGateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = LaterTipGate(userDefaults: defaults)

        gate.noteAppOpened(now: day1)
        gate.noteAppOpened(now: day1)
        #expect(gate.nextTip(visitedMunicipalityCount: 5, hiddenGestureLevel: 0, now: day1) == nil)

        gate.noteAppOpened(now: day2)
        #expect(gate.nextTip(visitedMunicipalityCount: 2, hiddenGestureLevel: 0, now: day2) == nil)
        #expect(gate.nextTip(visitedMunicipalityCount: 3, hiddenGestureLevel: 0, now: day2) == .liftArea)

        gate.show(.liftArea, now: day2)
        gate.hide()
        #expect(gate.nextTip(visitedMunicipalityCount: 3, hiddenGestureLevel: 0, now: day2) == nil)
        #expect(gate.nextTip(visitedMunicipalityCount: 3, hiddenGestureLevel: 0, now: day3) == .liftArea)
    }

    @Test func 自分で見つけた操作や閉じた案内は出さない() throws {
        let name = "LaterTipGateTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let gate = LaterTipGate(userDefaults: defaults)
        gate.noteAppOpened(now: day1)
        gate.noteAppOpened(now: day2)

        #expect(gate.nextTip(visitedMunicipalityCount: 3, hiddenGestureLevel: 1, now: day2) == .swipeUp)
        gate.markDone(.swipeUp)
        #expect(gate.nextTip(visitedMunicipalityCount: 3, hiddenGestureLevel: 1, now: day2) == nil)
    }
}

import CoreLocation
import Foundation
import Testing
@testable import WAGhack

struct TravelLookupTests {
    private func point(_ longitude: Double, _ latitude: Double) -> CLLocation {
        CLLocation(coordinate: .init(latitude: latitude, longitude: longitude), altitude: 0,
                   horizontalAccuracy: 20, verticalAccuracy: -1, timestamp: .now)
    }

    @Test func 余白のない街は旅行表示だけの候補にする() async {
        let lookup = AlertBoundaryLookup()
        // 千代田区の東端から約30m。精度20m + 余白50mには満たない。
        let east = point(139.768, 35.68)
        #expect(await lookup.travelLookup(east) == .near("13101"))
        #expect(await lookup.lookup(east) == .uncertain)
        #expect(await lookup.travelLookup(point(139.76, 35.68)) == .inside("13101"))
        #expect(await lookup.travelLookup(point(150, 39)) == .uncertain)
    }

    @Test func 長崎市は旅行中も通知と自動記録でも端末内で判定する() async {
        let lookup = AlertBoundaryLookup()
        let nagasaki = point(129.87, 32.75)
        #expect(await lookup.lookup(nagasaki) == .inside("42201"))
        #expect(await lookup.travelLookup(nagasaki) == .inside("42201"))
        // 前回の結果を捨てて索引から読み直しても、同じ街になる。
        await lookup.clear()
        #expect(await lookup.lookup(nagasaki) == .inside("42201"))
    }

    @Test func WatchとSiriは離島の多い県でも街を答え境界と海上では答えない() async {
        let lookup = AlertBoundaryLookup()
        let towns = [("42201", 129.87, 32.75), ("38201", 132.7656, 33.8455), ("46201", 130.55, 31.596),
                     ("47207", 124.18, 24.40), ("15224", 138.37, 38.02)]
        for (code, longitude, latitude) in towns {
            #expect(await lookup.currentTown(point(longitude, latitude)) == code)
        }
        #expect(await lookup.currentTown(point(139.768, 35.68)) == nil)
        #expect(await lookup.currentTown(point(150, 39)) == nil)
    }
}

@MainActor
struct TravelBoundaryPolicyTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func fix(_ second: Double, _ meters: Double, accuracy: Double = 12) -> CLLocation {
        CLLocation(coordinate: .init(latitude: 35.68 + meters / 111_000, longitude: 139.768), altitude: 0,
                   horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: start.addingTimeInterval(second))
    }

    @Test func 電車で境界沿いを移動すると二度目で切り替えて揺り戻しを抑える() {
        var policy = TravelBoundaryPolicy()
        let east = TravelBoundaryResult.near("13101")
        let west = TravelBoundaryResult.near("13102")
        #expect(policy.displayCode(for: east, fix: fix(0, 0), current: "13102") == nil)
        #expect(policy.displayCode(for: east, fix: fix(2, 40), current: "13102") == "13101")
        #expect(policy.displayCode(for: west, fix: fix(3, 60), current: "13101") == nil)
        #expect(policy.displayCode(for: west, fix: fix(4, 80), current: "13101") == nil)
        #expect(policy.displayCode(for: .inside("13102"), fix: fix(5, 100), current: "13101") == "13102")
    }

    @Test func 停車中や測位の途切れと粗い位置では街を変更しない() {
        var policy = TravelBoundaryPolicy()
        let town = TravelBoundaryResult.near("13101")
        for fix in [fix(0, 0), fix(2, 5), fix(25, 150), fix(26, 170, accuracy: 120), fix(27, 190)] {
            #expect(policy.displayCode(for: town, fix: fix, current: "13102") == nil)
        }
        #expect(policy.displayCode(for: .uncertain, fix: fix(28, 210), current: "13102") == nil)
        #expect(policy.displayCode(for: town, fix: fix(29, 230), current: "13102") == nil)
    }

    @Test func 境界付近で止まっていても表示中の街と最初の街は確認できる() {
        var policy = TravelBoundaryPolicy()
        let town = TravelBoundaryResult.near("13101")
        #expect(policy.displayCode(for: town, fix: fix(0, 0), current: nil) == nil)
        #expect(policy.displayCode(for: town, fix: fix(3, 1), current: nil) == "13101")
        #expect(policy.displayCode(for: town, fix: fix(300, 1), current: "13101") == "13101")
        #expect(policy.displayCode(for: town, fix: fix(301, 1, accuracy: 120), current: "13101") == nil)
    }

    @Test func 境界沿いの連続測位で高精度の時間を延長しない() {
        var policy = TravelBoundaryPolicy()
        let results = [0, 20, 59, 60].map { seconds in
            policy.beginBurst(at: start.addingTimeInterval(Double(seconds)))
        }
        #expect(results == [true, false, false, true])
    }
}

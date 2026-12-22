import CoreLocation
import Foundation
import Testing
@testable import WAGhack

struct AlertBoundaryLookupTests {
    private func sample(_ longitude: Double, _ latitude: Double = 35.68, accuracy: Double = 20) -> CLLocation {
        CLLocation(coordinate: .init(latitude: latitude, longitude: longitude),
                   altitude: 0, horizontalAccuracy: accuracy, verticalAccuracy: -1, timestamp: .now)
    }

    @Test func 東京の移動中に同じ区域と隣の区域を判定し粗い測位で確定しない() async {
        let lookup = AlertBoundaryLookup()
        #expect(await lookup.lookup(sample(139.76)) == .inside("13101"))
        #expect(await lookup.lookup(sample(139.763)) == .inside("13101"))
        #expect(await lookup.lookup(sample(139.763, accuracy: 600)) == .uncertain)
        #expect(await lookup.lookup(sample(139.72)) == .inside("13104"))
        #expect(await lookup.lookup(sample(139.7)) == .inside("13113"))
        #expect(await lookup.lookup(sample(139.67, accuracy: 80)) == .uncertain)
        #expect(await lookup.lookup(sample(139.65)) == .inside("13115"))
        await lookup.clear()
        #expect(await lookup.lookup(sample(139.65)) == .inside("13115"))
        #expect(await lookup.lookup(sample(141.35, 43.06)) == .inside("01101"))
    }

    @Test func 海や境界付近では保留し索引欠損だけ従来経路へ戻す() async {
        let lookup = AlertBoundaryLookup()
        #expect(await lookup.lookup(sample(150, 39)) == .uncertain)
        #expect(await lookup.lookup(sample(139.76, 35.66)) == .uncertain)
        // 島の多い市町村も端末内で判定する(以前は候補が64KiBを超えて住所照合へ戻っていた)。
        #expect(await lookup.lookup(sample(142.19, 27.08)) != .unavailable)
        #expect(await lookup.lookup(sample(129.8696, 32.7523)) == .inside("42201"))
        #expect(await lookup.lookup(sample(141.3028, 38.4345)) == .inside("04202"))
        let missing = AlertBoundaryLookup(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        #expect(await missing.lookup(sample(139.76)) == .unavailable)
    }

    @Test func 穴の境界までの距離も考慮する() throws {
        func rectangle(_ size: Double) -> [CLLocationCoordinate2D] {
            [(-size, -size), (size, -size), (size, size), (-size, size)].map {
                CLLocationCoordinate2D(latitude: 35 + $0.1, longitude: 139 + $0.0)
            }
        }
        let outer = rectangle(0.01)
        let box = try #require(GeoBoundingBox(enclosing: outer))
        let polygon = BoundaryPolygon(exterior: outer, holes: [rectangle(0.003)], boundingBox: box)
        let point = CLLocationCoordinate2D(latitude: 35, longitude: 139.004)
        #expect(abs(AlertBoundaryLookup.clearance(from: point, in: polygon) - 76) < 0.1)
    }
}

extension AlertBoundaryLookupTests {
    @Test func 関東の模擬経路で一分ごとの位置の間にある町も候補になる() async {
        let lookup = AlertBoundaryLookup()
        let length = hypot(0.12 * 111000 * cos(36.12 * Double.pi / 180), 0.88 * 111000)
        var codes = Set<String>()
        var sparse = Set<String>()
        var ambiguous = 0
        for i in 0..<197 {
            let t = Double(i) * 500 / length
            let point = sample(139.76 + 0.12 * t, 35.68 + 0.88 * t, accuracy: 50)
            switch await lookup.lookup(point) {
            case .inside(let code):
                codes.insert(code)
                if i.isMultiple(of: 9) { sparse.insert(code) }
            case .uncertain: ambiguous += 1
            case .unavailable: Issue.record("この経路は端末内で判定可能")
            }
        }
        #expect(codes.isStrictSuperset(of: sparse))
        #expect(ambiguous > 0)
    }
}

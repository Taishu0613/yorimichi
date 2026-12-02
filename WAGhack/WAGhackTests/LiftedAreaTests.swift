import CoreGraphics
import CoreLocation
import SwiftUI
import Testing
@testable import WAGhack

struct MapAreaLiftSwipeTests {
    @Test func 上へ十分に払ったら詳細を開く() {
        #expect(MapAreaLiftSwipe.opensDetail(after: CGSize(width: 0, height: -MapAreaLiftSwipe.openDistance)))
        #expect(MapAreaLiftSwipe.opensDetail(after: CGSize(width: 20, height: -120)))
    }

    @Test func 少しずらしただけでは開かない() {
        #expect(!MapAreaLiftSwipe.opensDetail(after: CGSize(width: 0, height: -(MapAreaLiftSwipe.openDistance - 1))))
    }

    @Test func 下や横に払っても開かない() {
        #expect(!MapAreaLiftSwipe.opensDetail(after: CGSize(width: 0, height: 120)))
        // 上へ十分に動かしていても、横の方が大きければ地図を見ている操作とみなす。
        #expect(!MapAreaLiftSwipe.opensDetail(after: CGSize(width: -150, height: -100)))
    }

    @Test func 形は指より遅れて上へ付いていき上限で止まる() {
        #expect(MapAreaLiftSwipe.liftOffset(for: CGSize(width: 0, height: -40)) == -20)
        #expect(MapAreaLiftSwipe.liftOffset(for: CGSize(width: 0, height: -1_000)) == -80)
    }

    @Test func 下へはほとんど動かさない() {
        #expect(MapAreaLiftSwipe.liftOffset(for: CGSize(width: 0, height: 1_000)) == 8)
    }
}

struct LiftedAreaOutlineTests {
    @Test func 島と穴をそれぞれ閉じた線にして画面の座標へ写す() {
        let polygon = BoundaryPolygon(
            exterior: [coordinate(0, 0), coordinate(10, 0), coordinate(10, 10), coordinate(0, 10)],
            holes: [[coordinate(4, 4), coordinate(6, 4), coordinate(6, 6), coordinate(4, 6)]],
            boundingBox: GeoBoundingBox(minLongitude: 0, minLatitude: 0, maxLongitude: 10, maxLatitude: 10)
        )
        // 経度をx、緯度をyとして10倍する写し方。
        let path = LiftedAreaOutline.path(for: [polygon]) { CGPoint(x: $0.longitude * 10, y: $0.latitude * 10) }

        #expect(path.boundingRect == CGRect(x: 0, y: 0, width: 100, height: 100))
        // 偶奇規則で塗るので、穴の中は形の外になる。
        #expect(path.contains(CGPoint(x: 20, y: 20), eoFill: true))
        #expect(!path.contains(CGPoint(x: 50, y: 50), eoFill: true))
    }

    @Test func 写せない点は飛ばし点が足りない輪は描かない() {
        let polygon = BoundaryPolygon(
            exterior: [coordinate(0, 0), coordinate(10, 0), coordinate(10, 10)],
            holes: [],
            boundingBox: GeoBoundingBox(minLongitude: 0, minLatitude: 0, maxLongitude: 10, maxLatitude: 10)
        )
        let path = LiftedAreaOutline.path(for: [polygon]) { $0.longitude == 10 && $0.latitude == 10 ? nil : CGPoint(x: $0.longitude, y: $0.latitude) }

        #expect(path.isEmpty)
    }

    private func coordinate(_ longitude: Double, _ latitude: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

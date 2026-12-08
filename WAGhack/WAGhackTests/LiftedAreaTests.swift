import CoreGraphics
import CoreLocation
import MapKit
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

struct LiftedAreaPlacementTests {
    private let visibleArea = CGRect(x: 0, y: 100, width: 400, height: 500)

    @Test func 浮かせた形は見える範囲の上半分に吹き出しの分を空けて置く() {
        let shapeArea = LiftedAreaPlacement.shapeArea(in: visibleArea)
        // 上半分(100〜350)から余白16ptと、上の吹き出しの64ptを除いた所。指が来やすい下半分には置かない。
        #expect(shapeArea == CGRect(x: 16, y: 180, width: 368, height: 154))
        #expect(shapeArea.maxY <= visibleArea.midY)
    }

    @Test func 小さな区域もいつもの大きさにして上半分の中央へ運ぶ() {
        let bounds = CGRect(x: 300, y: 500, width: 40, height: 20)
        let placement = LiftedAreaPlacement.centered(outlineBounds: bounds, in: visibleArea)

        // 長い方の辺が200ptになる(収める範囲は368×154ptなので収まる)。
        #expect(abs(placement.scale - 5) < 0.001)
        let shapeArea = LiftedAreaPlacement.shapeArea(in: visibleArea)
        let center = placement.apply(to: CGPoint(x: bounds.midX, y: bounds.midY))
        #expect(abs(center.x - shapeArea.midX) < 0.001 && abs(center.y - shapeArea.midY) < 0.001)
    }

    @Test func 地図の縮尺によらず同じ大きさで見せる() {
        // 引いた地図(小さく写った形)と寄った地図(大きく写った形)で、浮かせた後の大きさは同じ。
        let small = CGRect(x: 300, y: 500, width: 10, height: 4)
        let large = CGRect(x: 0, y: 0, width: 1_000, height: 400)
        let smallPlaced = LiftedAreaPlacement.centered(outlineBounds: small, in: visibleArea)
        let largePlaced = LiftedAreaPlacement.centered(outlineBounds: large, in: visibleArea)
        #expect(abs(small.width * smallPlaced.scale - LiftedAreaPlacement.displaySide) < 0.001)
        #expect(abs(large.width * largePlaced.scale - LiftedAreaPlacement.displaySide) < 0.001)
        // 収める範囲(上半分から余白と吹き出しを除いて368×154pt)より大きくはしない。
        let capped = LiftedAreaPlacement.centered(outlineBounds: small, in: visibleArea, side: 1_000)
        #expect(abs(capped.scale - 36.8) < 0.001)
    }

    @Test func 大きな区域は余白を残して上半分に収まるまで縮める() {
        let bounds = CGRect(x: -200, y: 0, width: 800, height: 400)
        let placement = LiftedAreaPlacement.centered(outlineBounds: bounds, in: visibleArea)

        let topLeft = placement.apply(to: CGPoint(x: bounds.minX, y: bounds.minY))
        let bottomRight = placement.apply(to: CGPoint(x: bounds.maxX, y: bounds.maxY))
        let available = LiftedAreaPlacement.shapeArea(in: visibleArea)
        #expect(topLeft.y >= available.minY - 0.001 && bottomRight.y <= available.maxY + 0.001)
        #expect(topLeft.x >= available.minX - 0.001 && bottomRight.x <= available.maxX + 0.001)
    }

    @Test func 見える範囲が分からなければその場で拡大するだけにする() {
        let bounds = CGRect(x: 100, y: 100, width: 50, height: 50)
        let placement = LiftedAreaPlacement.centered(outlineBounds: bounds, in: .zero, fallbackScale: 1.08)

        let center = placement.apply(to: CGPoint(x: bounds.midX, y: bounds.midY))
        #expect(abs(center.x - bounds.midX) < 0.001 && abs(center.y - bounds.midY) < 0.001)
        #expect(placement.scale == 1.08)
    }
}

@MainActor
struct LiftedAreaToneTests {
    @Test func 区は地図と同じく訪問済み_23区の紫_政令市の青の順で色を決める() {
        // 23区を1つ(千代田区)訪れているので、まだの23区の区は紫。訪れた区は紫より訪問済みを優先する。
        let visited: Set<String> = ["13101"]
        let cityWards: Set<String> = ["14131"]
        #expect(LiftedAreaTone.municipality(code: "13101", visitedCodes: visited, visitedCityWardCodes: cityWards)
            == .municipality(isVisited: true, tint: .none))
        #expect(LiftedAreaTone.municipality(code: "13113", visitedCodes: visited, visitedCityWardCodes: cityWards)
            == .municipality(isVisited: false, tint: .tokyoSpecialWards))
        #expect(LiftedAreaTone.municipality(code: "14131", visitedCodes: visited, visitedCityWardCodes: cityWards)
            == .municipality(isVisited: false, tint: .designatedCity))
        #expect(LiftedAreaTone.municipality(code: "13201", visitedCodes: visited, visitedCityWardCodes: cityWards)
            == .municipality(isVisited: false, tint: .none))
        // 23区を1つも訪れていなければ、23区の区も紫にしない(地図でも紫を出さない)。
        #expect(LiftedAreaTone.municipality(code: "13113", visitedCodes: [], visitedCityWardCodes: [])
            == .municipality(isVisited: false, tint: .none))
    }
}

struct AreaPressLevelsTests {
    @Test func いくつもの県が見えるほど引いていれば県から市そして区へ降りる() {
        #expect(AreaPressLevels.levels(visibleWidthMeters: 200_000, isInCity: true, cityFitsOnScreen: true)
            == [.prefecture, .designatedCity, .municipality])
        // 政令市・23区の外なら、県から市区町村へ直接降りる。
        #expect(AreaPressLevels.levels(visibleWidthMeters: 200_000, isInCity: false, cityFitsOnScreen: false)
            == [.prefecture, .municipality])
        // 横幅80kmちょうどから県で始める。
        #expect(AreaPressLevels.levels(visibleWidthMeters: 80_000, isInCity: false, cityFitsOnScreen: false)
            == [.prefecture, .municipality])
        #expect(AreaPressLevels.levels(visibleWidthMeters: 79_000, isInCity: false, cityFitsOnScreen: false) == [.municipality])
    }

    @Test func 中くらいの縮尺では市が収まれば市から始める() {
        #expect(AreaPressLevels.levels(visibleWidthMeters: 60_000, isInCity: true, cityFitsOnScreen: true)
            == [.designatedCity, .municipality])
        #expect(AreaPressLevels.levels(visibleWidthMeters: 60_000, isInCity: false, cityFitsOnScreen: false) == [.municipality])
    }

    @Test func 寄っていれば区から始める() {
        #expect(AreaPressLevels.levels(visibleWidthMeters: 8_000, isInCity: true, cityFitsOnScreen: false) == [.municipality])
        #expect(AreaPressLevels.levels(visibleWidthMeters: nil, isInCity: true, cityFitsOnScreen: false) == [.municipality])
    }
}

struct DesignatedCityPressPolicyTests {
    @Test func 市が画面に収まるくらい引いていれば市まるごとを選ぶ() {
        let city = MKMapRect(x: 0, y: 0, width: 100, height: 80)
        #expect(DesignatedCityPressPolicy.selectsWholeCity(cityRect: city, visibleRect: MKMapRect(x: 0, y: 0, width: 120, height: 200)))
    }

    @Test func 市がはみ出すくらい寄っていれば区を選ぶ() {
        let city = MKMapRect(x: 0, y: 0, width: 100, height: 80)
        #expect(!DesignatedCityPressPolicy.selectsWholeCity(cityRect: city, visibleRect: MKMapRect(x: 0, y: 0, width: 90, height: 200)))
        #expect(!DesignatedCityPressPolicy.selectsWholeCity(cityRect: city, visibleRect: MKMapRect(x: 0, y: 0, width: 120, height: 70)))
    }

    @Test func 表示範囲がまだ分からなければ区を選ぶ() {
        let city = MKMapRect(x: 0, y: 0, width: 100, height: 80)
        #expect(!DesignatedCityPressPolicy.selectsWholeCity(cityRect: city, visibleRect: MKMapRect.null))
    }

    @Test func 指をほとんど動かしていなければ押し続けているとみなす() {
        #expect(DesignatedCityPressPolicy.isHoldingStill(CGSize(width: 3, height: -4)))
        #expect(!DesignatedCityPressPolicy.isHoldingStill(CGSize(width: 0, height: -20)))
    }

    @Test func 島をすべて囲む範囲を返す() {
        let west = BoundaryPolygon(
            exterior: [], holes: [], boundingBox: GeoBoundingBox(minLongitude: 136.8, minLatitude: 35.1, maxLongitude: 136.9, maxLatitude: 35.2)
        )
        let east = BoundaryPolygon(
            exterior: [], holes: [], boundingBox: GeoBoundingBox(minLongitude: 137.0, minLatitude: 35.0, maxLongitude: 137.1, maxLatitude: 35.1)
        )
        let rect = DesignatedCityPressPolicy.mapRect(of: [west, east])
        let northWest = MKMapPoint(CLLocationCoordinate2D(latitude: 35.2, longitude: 136.8))
        let southEast = MKMapPoint(CLLocationCoordinate2D(latitude: 35.0, longitude: 137.1))
        #expect(abs(rect.minX - northWest.x) < 1 && abs(rect.minY - northWest.y) < 1)
        #expect(abs(rect.maxX - southEast.x) < 1 && abs(rect.maxY - southEast.y) < 1)
    }
}

/// 東京都は本土だけ浮かせる(1.8.0 (30))。
struct LiftedAreaIslandsTests {
    private func island(_ minLongitude: Double, _ minLatitude: Double) -> BoundaryPolygon {
        let ring = [
            CLLocationCoordinate2D(latitude: minLatitude, longitude: minLongitude),
            CLLocationCoordinate2D(latitude: minLatitude, longitude: minLongitude + 0.2),
            CLLocationCoordinate2D(latitude: minLatitude + 0.2, longitude: minLongitude + 0.2),
            CLLocationCoordinate2D(latitude: minLatitude + 0.2, longitude: minLongitude),
            CLLocationCoordinate2D(latitude: minLatitude, longitude: minLongitude),
        ]
        return BoundaryPolygon(exterior: ring, holes: [], boundingBox: GeoBoundingBox(enclosing: ring)!)
    }

    /// 本土(緯度35.6)・大島(34.7)・父島(27.0)の3つの島を持つ区域。
    private func islands(code: String) -> AdministrativeBoundary {
        AdministrativeBoundary(
            code: code, name: code, prefectureCode: code,
            polygons: [island(139.3, 35.6), island(139.3, 34.7), island(142.1, 27.0)]
        )
    }

    @Test func 東京都を浮かせるときは伊豆諸島と小笠原諸島を除く() {
        let polygons = LiftedAreaIslands.polygonsToLift(
            of: islands(code: "13"), as: .prefecture, pressedAt: CLLocationCoordinate2D(latitude: 35.7, longitude: 139.4)
        )

        #expect(polygons.map(\.boundingBox.minLatitude) == [35.6])
    }

    @Test func 東京都の離れた島を押したときは島も含めて浮かせる() {
        let polygons = LiftedAreaIslands.polygonsToLift(
            of: islands(code: "13"), as: .prefecture, pressedAt: CLLocationCoordinate2D(latitude: 34.8, longitude: 139.4)
        )

        #expect(polygons.count == 3)
    }

    @Test func 東京都以外の県は離れた島も浮かせる() {
        let polygons = LiftedAreaIslands.polygonsToLift(
            of: islands(code: "46"), as: .prefecture, pressedAt: CLLocationCoordinate2D(latitude: 35.7, longitude: 139.4)
        )

        #expect(polygons.count == 3)
    }
}

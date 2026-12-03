import CoreGraphics
import Foundation
import MapKit
import Testing
import SwiftUI
import UIKit
@testable import WAGhack

/// 1.8.0 (29)の見本。地図を長押しして浮かせた区域が、隠れていない地図の範囲の中央へ運ばれる様子を、
/// 長押しする前・浮かせた後の2枚ずつ書き出す(区と、政令指定都市まるごと、東京23区まるごと)。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_MAP_LIFT_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/MapLiftSampleRenderer ...`
/// 画面の上のヘッダーと下のフッターは、アプリと同じくらいの高さの白い帯で代わりに描く。灰色の丸は押している指の位置。
@MainActor
struct MapLiftSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["MAP_LIFT_SAMPLE_DIR"]
    private static let windowSize = CGSize(width: 402, height: 874)

    @Test(.enabled(if: outputDirectory != nil))
    func 渋谷区を浮かせて中央へ運ぶ見本を書き出す() async throws {
        // 渋谷区の南(恵比寿のあたり)を、画面の下の方で押す。
        try await render(
            name: "ward-shibuya",
            region: region(latitude: 35.705, longitude: 139.705, span: 0.09),
            press: CLLocationCoordinate2D(latitude: 35.648, longitude: 139.708),
            liftsWholeCity: false
        )
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 名古屋市まるごとを浮かせて中央へ運ぶ見本を書き出す() async throws {
        // 名古屋市南区を、画面の下の方で押す。市が画面に収まるくらい引いているので、市まるごとを浮かせる。
        try await render(
            name: "city-nagoya",
            region: region(latitude: 35.17, longitude: 136.92, span: 0.3),
            press: CLLocationCoordinate2D(latitude: 35.095, longitude: 136.93),
            liftsWholeCity: true
        )
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 東京23区まるごとを浮かせて中央へ運ぶ見本を書き出す() async throws {
        // 江戸川区を、画面の下の方で押す。23区が画面に収まるくらい引いているので、23区まるごとを浮かせる。
        try await render(
            name: "tokyo23-whole",
            region: region(latitude: 35.72, longitude: 139.73, span: 0.36),
            press: CLLocationCoordinate2D(latitude: 35.66, longitude: 139.87),
            liftsWholeCity: true
        )
    }

    /// 1.8.0 (30)の見本。23区まるごとを浮かせてから区(江戸川区)へ切り替える演出を、切り替える前・途中5枚(切り替えてからの時間)・後で書き出す。
    @Test(.enabled(if: outputDirectory != nil))
    func 東京23区まるごとから区へ切り替える演出の見本を書き出す() async throws {
        try await render(
            name: "tokyo23-narrowing",
            region: region(latitude: 35.72, longitude: 139.73, span: 0.36),
            press: CLLocationCoordinate2D(latitude: 35.66, longitude: 139.87),
            liftsWholeCity: true,
            narrowsToWard: true
        )
    }

    /// 1.8.0 (30)の見本。全国ページで東京都を浮かせると、伊豆諸島・小笠原諸島を除いた本土だけが浮く。
    @Test(.enabled(if: outputDirectory != nil))
    func 東京都を本土だけ浮かせる見本を書き出す() async throws {
        try await render(
            name: "prefecture-tokyo",
            region: region(latitude: 35.4, longitude: 139.5, span: 3.2),
            press: CLLocationCoordinate2D(latitude: 35.68, longitude: 139.45),
            liftsWholeCity: false,
            showsPrefectures: true
        )
    }

    private func render(
        name: String, region: MKCoordinateRegion, press: CLLocationCoordinate2D, liftsWholeCity: Bool,
        narrowsToWard: Bool = false, showsPrefectures: Bool = false
    ) async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = MunicipalityPuzzleStore()
        if showsPrefectures {
            store.setDisplayMode(.prefecturesOnly)
        }
        let topLeft = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude + region.span.latitudeDelta / 2, longitude: region.center.longitude - region.span.longitudeDelta / 2
        ))
        let bottomRight = MKMapPoint(CLLocationCoordinate2D(
            latitude: region.center.latitude - region.span.latitudeDelta / 2, longitude: region.center.longitude + region.span.longitudeDelta / 2
        ))
        let visibleRect = MKMapRect(x: topLeft.x, y: topLeft.y, width: bottomRight.x - topLeft.x, height: bottomRight.y - topLeft.y)
        store.showRegion(region, scale: BoundaryMapScale(visibleRect: visibleRect, mapWidthPoints: Self.windowSize.width))
        let controller = MapAreaLiftController()
        let trigger = MapLiftSampleTrigger()
        let view = MapLiftSampleView(
            store: store, region: region, controller: controller, trigger: trigger,
            press: press, liftsWholeCity: liftsWholeCity, showsPrefectures: showsPrefectures, size: Self.windowSize
        )
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.windowSize)
        window.rootViewController = UIHostingController(rootView: view)
        window.windowLevel = .alert + 1
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(6))
        try write(window, to: directory.appendingPathComponent("\(name)-1-before.png"))
        trigger.lift?()
        try await Task.sleep(for: .seconds(2))
        #expect(controller.liftedArea != nil)
        try write(window, to: directory.appendingPathComponent("\(name)-2-lifted.png"))
        if narrowsToWard {
            // 押し続けて区に切り替わったところから、演出の途中(大きくなりかけ・区が現れかけ)と、落ち着いた後を撮る。
            trigger.narrow?()
            var elapsed = 0
            for (index, milliseconds) in [80, 170, 260, 360, 460].enumerated() {
                try await Task.sleep(for: .milliseconds(milliseconds - elapsed))
                elapsed = milliseconds
                try write(window, to: directory.appendingPathComponent("\(name)-3-mid\(index + 1)-\(milliseconds)ms.png"))
            }
            try await Task.sleep(for: .seconds(1))
            #expect(controller.narrowing == nil)
            try write(window, to: directory.appendingPathComponent("\(name)-5-ward.png"))
        }
        window.isHidden = true
    }

    private func write(_ window: UIWindow, to url: URL) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: Self.windowSize, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(image.pngData()).write(to: url)
    }

    private func region(latitude: Double, longitude: Double, span: Double) -> MKCoordinateRegion {
        MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
            span: MKCoordinateSpan(latitudeDelta: span, longitudeDelta: span)
        )
    }
}

/// テストから、地図を写せるようになった後に浮かせるための入口。
@MainActor
private final class MapLiftSampleTrigger {
    var lift: (() -> Void)?
    var narrow: (() -> Void)?
}

private struct MapLiftSampleView: View {
    /// アプリのヘッダー(進み具合と現在地)とフッター(記録ボタン)くらいの高さ。
    private static let headerHeight: CGFloat = 170
    private static let footerHeight: CGFloat = 120

    let store: MunicipalityPuzzleStore
    let region: MKCoordinateRegion
    let controller: MapAreaLiftController
    let trigger: MapLiftSampleTrigger
    let press: CLLocationCoordinate2D
    let liftsWholeCity: Bool
    let showsPrefectures: Bool
    let size: CGSize

    @State private var pressLocation: CGPoint?

    var body: some View {
        MapReader { proxy in
            Map(initialPosition: .region(region), interactionModes: []) {
                MunicipalityPuzzleLayer(
                    municipalityPieces: store.municipalityPieces,
                    municipalityPieceStrokes: store.municipalityPieceStrokes,
                    municipalityMeshLines: store.municipalityMeshLines,
                    showsMunicipalityMesh: store.showsUnvisitedMunicipalities,
                    prefectureBorders: store.prefectureBorders,
                    prefectureAreas: store.prefectureAreas,
                    visitedCodes: [],
                    designatedCityOutlines: store.designatedCityOutlines,
                    designatedCities: DesignatedCityMapState(visitedKeys: [], completedKeys: []),
                    frameLines: store.frameLines,
                    completedPrefectureCodes: [],
                    currentCode: nil,
                    prefectureConquestLevels: showsPrefectures ? [:] : nil,
                    emphasis: nil,
                    lineWidths: store.lineWidths
                )
            }
            .overlay { MapLiftedAreaOverlay(controller: controller) }
            .overlay(alignment: .top) {
                Color.white.opacity(0.9).frame(height: Self.headerHeight)
                    .overlay { Text("ヘッダー").foregroundStyle(.secondary) }
            }
            .overlay(alignment: .bottom) {
                Color.white.opacity(0.9).frame(height: Self.footerHeight)
                    .overlay { Text("フッター").foregroundStyle(.secondary) }
            }
            .overlay {
                if let pressLocation {
                    Circle().fill(.gray.opacity(0.55)).frame(width: 46, height: 46).position(pressLocation)
                }
            }
            .ignoresSafeArea()
            .onAppear {
                trigger.lift = { lift(proxy: proxy) }
                trigger.narrow = { narrow(proxy: proxy) }
            }
        }
    }

    private func lift(proxy: MapProxy) {
        guard let point = proxy.convert(press, to: .local), let ward = store.area(at: press) else { return }
        let boundary = liftsWholeCity ? (store.designatedCity(ofWard: ward) ?? ward) : ward
        let kind: LiftedArea.Kind = showsPrefectures ? .prefecture : (liftsWholeCity ? .designatedCity : .municipality)
        pressLocation = point
        controller.lift(liftedArea(of: boundary, as: kind, at: point, proxy: proxy))
    }

    /// アプリ(`MapScreen.narrowToWardAfterHolding`)と同じく、押している所の区へ切り替える。
    private func narrow(proxy: MapProxy) {
        guard let point = proxy.convert(press, to: .local), let ward = store.area(at: press) else { return }
        let wardLines = LiftedAreaOutline.path(for: store.wards(inSameCityAs: ward).flatMap(\.polygons)) {
            proxy.convert($0, to: .local)
        }
        controller.narrow(to: liftedArea(of: ward, as: .municipality, at: point, proxy: proxy), wardLines: wardLines)
    }

    private func liftedArea(
        of boundary: AdministrativeBoundary, as kind: LiftedArea.Kind, at point: CGPoint, proxy: MapProxy
    ) -> LiftedArea {
        let polygons = LiftedAreaIslands.polygonsToLift(of: boundary, as: kind, pressedAt: press)
        return LiftedArea(
            area: PressedAreaName(code: boundary.code, name: boundary.name, coordinate: press),
            kind: kind,
            isVisited: false,
            outline: LiftedAreaOutline.path(for: polygons) { proxy.convert($0, to: .local) },
            pressLocation: point,
            visibleArea: CGRect(
                x: 0, y: Self.headerHeight, width: size.width, height: size.height - Self.headerHeight - Self.footerHeight
            )
        )
    }
}

import CoreGraphics
import Foundation
import MapKit
import Testing
import SwiftUI
import UIKit
@testable import WAGhack

/// 地図を長押しして浮かせた区域の見本。長押しする前・浮かせた後の2枚ずつ書き出す。ふだんのテストでは動かさない。
/// 1.8.0 (32)から、浮かせた形は見える範囲の上半分へ運び(吹き出しは形の上)、地図と同じ色で描く。
///
/// `TEST_RUNNER_MAP_LIFT_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/MapLiftSampleRenderer ...`
/// 画面の上のヘッダーと下のフッターは、アプリと同じくらいの高さの白い帯で代わりに描く。灰色の丸は押している指の位置で、
/// 画面の下の真ん中あたり(親指で押す所)に来るよう地図の範囲を決める。
/// 訪問記録は架空のもの(千代田区・渋谷区・江戸川区と名古屋市中区)。東京都の制覇率の段階も見本のために決めている。
@MainActor
struct MapLiftSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["MAP_LIFT_SAMPLE_DIR"]
    private static let windowSize = CGSize(width: 402, height: 874)
    fileprivate static let visitedCodes: Set<String> = ["13101", "13113", "13123", "23106"]
    fileprivate static let visitedCityKeys: Set<String> = [DesignatedCity.key(prefectureCode: "23", cityName: "名古屋市")]
    fileprivate static let prefectureLevels: [String: PrefectureConquestLevel] = ["13": .quarter, "23": .started]

    @Test(.enabled(if: outputDirectory != nil))
    func 訪れていない区を浮かせる見本を書き出す() async throws {
        // 川崎市中原区(川崎市は訪れていないので、地図では塗らずに灰色の線だけ)。
        try await render(name: "ward-unvisited", press: CLLocationCoordinate2D(latitude: 35.575, longitude: 139.655), span: 0.09,
                         levels: [.municipality])
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 訪れていない23区の区を浮かせる見本を書き出す() async throws {
        // 新宿区(23区を訪れているので、地図ではまだの区を薄い紫で塗っている)。
        try await render(name: "ward-unvisited-tokyo23", press: CLLocationCoordinate2D(latitude: 35.694, longitude: 139.703), span: 0.09,
                         levels: [.municipality])
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 訪れた区を浮かせる見本を書き出す() async throws {
        try await render(name: "ward-visited", press: CLLocationCoordinate2D(latitude: 35.648, longitude: 139.708), span: 0.09,
                         levels: [.municipality])
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 東京23区まるごとを浮かせる見本を書き出す() async throws {
        try await render(name: "tokyo23-whole", press: CLLocationCoordinate2D(latitude: 35.68, longitude: 139.8), span: 0.36,
                         levels: [.designatedCity])
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 名古屋市まるごとを浮かせる見本を書き出す() async throws {
        try await render(name: "city-nagoya", press: CLLocationCoordinate2D(latitude: 35.12, longitude: 136.92), span: 0.3,
                         levels: [.designatedCity])
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 全国ページで東京都を浮かせる見本を書き出す() async throws {
        try await render(name: "prefecture-tokyo", press: CLLocationCoordinate2D(latitude: 35.68, longitude: 139.45), span: 3.2,
                         levels: [.prefecture], showsPrefectures: true)
    }

    /// 引いた地図で江戸川区を押し続け、東京都(本土) → 23区 → 江戸川区と一段ずつ降りる。色も上の段から下の段へ移る。
    @Test(.enabled(if: outputDirectory != nil))
    func 引いた地図で県から23区そして区へ降りる見本を書き出す() async throws {
        try await render(name: "zoomed-out-steps", press: CLLocationCoordinate2D(latitude: 35.68, longitude: 139.87), span: 1.9,
                         levels: [.prefecture, .designatedCity, .municipality])
    }

    /// 押す所`press`が画面の下の真ん中あたりに来る範囲。
    private func render(
        name: String, press: CLLocationCoordinate2D, span: Double, levels: [LiftedArea.Kind], showsPrefectures: Bool = false
    ) async throws {
        // 縦長の画面では表示される緯度の幅が指定の約2倍になるので、0.35倍北へずらすと押す所が下から3割ほどの所に来る。
        try await render(
            name: name,
            region: region(latitude: press.latitude + span * 0.35, longitude: press.longitude, span: span),
            press: press, levels: levels, showsPrefectures: showsPrefectures
        )
    }

    /// - Parameter levels: 浮かせる段を浮かせる順に(`AreaPressLevels`)。2つ目以降は押し続けて一段ずつ降りる。
    private func render(
        name: String, region: MKCoordinateRegion, press: CLLocationCoordinate2D, levels: [LiftedArea.Kind],
        showsPrefectures: Bool = false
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
            press: press, levels: levels, showsPrefectures: showsPrefectures, size: Self.windowSize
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
        for step in 1..<max(levels.count, 1) {
            // 押し続けて下の段に切り替わったところから、演出の途中(大きくなりかけ・下の段が現れかけ)と、落ち着いた後を撮る。
            trigger.narrow?()
            var elapsed = 0
            for (index, milliseconds) in [80, 170, 260, 360, 460].enumerated() {
                try await Task.sleep(for: .milliseconds(milliseconds - elapsed))
                elapsed = milliseconds
                try write(window, to: directory.appendingPathComponent("\(name)-\(step + 2)-mid\(index + 1)-\(milliseconds)ms.png"))
            }
            try await Task.sleep(for: .seconds(1))
            #expect(controller.narrowing == nil)
            try write(window, to: directory.appendingPathComponent("\(name)-\(step + 2)-settled-\(levels[step]).png"))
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
    let levels: [LiftedArea.Kind]
    let showsPrefectures: Bool
    let size: CGSize

    @State private var pressLocation: CGPoint?
    /// 今浮かせている段(`levels`の位置)。
    @State private var levelIndex = 0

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
                    visitedCodes: MapLiftSampleRenderer.visitedCodes,
                    designatedCityOutlines: store.designatedCityOutlines,
                    designatedCities: DesignatedCityMapState(visitedKeys: MapLiftSampleRenderer.visitedCityKeys),
                    frameLines: store.frameLines,
                    completedPrefectureCodes: [],
                    currentCode: nil,
                    prefectureConquestLevels: showsPrefectures ? MapLiftSampleRenderer.prefectureLevels : nil,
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
        guard let point = proxy.convert(press, to: .local), let first = levels.first,
              let boundary = boundary(for: first) else { return }
        pressLocation = point
        levelIndex = 0
        controller.lift(liftedArea(of: boundary, as: first, at: point, proxy: proxy))
    }

    /// アプリ(`MapScreen.stepDownWhileHolding`)と同じく、押している所の一段下の区域へ切り替える。
    private func narrow(proxy: MapProxy) {
        guard let point = proxy.convert(press, to: .local), levelIndex + 1 < levels.count,
              let upper = boundary(for: levels[levelIndex]), let lower = boundary(for: levels[levelIndex + 1]),
              let ward = store.area(at: press) else { return }
        let innerPolygons: [BoundaryPolygon] = switch levels[levelIndex] {
        case .prefecture:
            store.municipalities(inPrefecture: upper.code).flatMap(\.polygons).filter { polygon in
                LiftedAreaIslands.polygonsToLift(of: upper, as: .prefecture, pressedAt: press)
                    .contains { $0.boundingBox.intersects(polygon.boundingBox) }
            }
        case .designatedCity: store.wards(inSameCityAs: ward).flatMap(\.polygons)
        case .municipality: []
        }
        let innerLines = LiftedAreaOutline.path(for: innerPolygons) { proxy.convert($0, to: .local) }
        levelIndex += 1
        var lowerArea = liftedArea(of: lower, as: levels[levelIndex], at: point, proxy: proxy)
        lowerArea.minimumSide = LiftedArea.steppedDownMinimumSide
        controller.narrow(to: lowerArea, wardLines: innerLines)
    }

    private func boundary(for kind: LiftedArea.Kind) -> AdministrativeBoundary? {
        guard let area = store.area(at: press) else { return nil }
        switch kind {
        case .prefecture: return showsPrefectures ? area : store.prefecture(code: area.prefectureCode)
        case .designatedCity: return store.designatedCity(ofWard: area)
        case .municipality: return area
        }
    }

    /// アプリ(`MapScreen.liftedAreaTone`)と同じ決め方。名古屋市の区はみな「訪れた市の区」とみなす。
    private func tone(of code: String, as kind: LiftedArea.Kind) -> LiftedAreaTone {
        switch kind {
        case .prefecture: .prefecture(MapLiftSampleRenderer.prefectureLevels[code] ?? .unvisited)
        case .designatedCity: .city(isTokyoSpecialWards: code == TokyoSpecialWards.key, isCompleted: false)
        case .municipality:
            LiftedAreaTone.municipality(
                code: code, visitedCodes: MapLiftSampleRenderer.visitedCodes,
                visitedCityWardCodes: Set((101...116).map { "23\($0)" })
            )
        }
    }

    private func liftedArea(
        of boundary: AdministrativeBoundary, as kind: LiftedArea.Kind, at point: CGPoint, proxy: MapProxy
    ) -> LiftedArea {
        let polygons = LiftedAreaIslands.polygonsToLift(of: boundary, as: kind, pressedAt: press)
        return LiftedArea(
            area: PressedAreaName(code: boundary.code, name: boundary.name, coordinate: press),
            kind: kind,
            isVisited: tone(of: boundary.code, as: kind) == .municipality(isVisited: true, tint: .none),
            outline: LiftedAreaOutline.path(for: polygons) { proxy.convert($0, to: .local) },
            tone: tone(of: boundary.code, as: kind),
            pressLocation: point,
            visibleArea: CGRect(
                x: 0, y: Self.headerHeight, width: size.width, height: size.height - Self.headerHeight - Self.footerHeight
            )
        )
    }
}

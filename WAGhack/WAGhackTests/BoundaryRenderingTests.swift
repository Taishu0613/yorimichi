import MapKit
import SwiftUI
import Testing
@testable import WAGhack

@MainActor
struct BoundaryRenderingTests {
    @Test func 地図描画用のキューで明暗両方の色を解決できる() async {
        let color = UIColor(MapOverlayColor.adaptiveOpacity(.systemBlue, light: 0.3, dark: 0.8))
        let colors = [color, UIColor(CompletedAreaStyle.prefectureBorder), UIColor(PrefectureBorderStyle.stroke), UIColor(Pop.paper)]
        let values = await resolvedAlphas(colors)
        #expect(abs(values[0] - 0.3) < 0.001)
        #expect(abs(values[1] - 0.8) < 0.001)
        #expect(values.dropFirst(2).allSatisfy { $0 == 1 })
    }

    // MapKitはメインアクター外で色を問い合わせる。Swift 6で実行時の分離違反を検出する。
    @concurrent
    private func resolvedAlphas(_ colors: [UIColor]) async -> [CGFloat] {
        colors.flatMap { color in
            [UIUserInterfaceStyle.light, .dark].map { style in
                color.resolvedColor(with: UITraitCollection(userInterfaceStyle: style)).cgColor.alpha
            }
        }
    }

    #if DEBUG
    @Test func メモリ警告後も表示と長押しを保ち同一範囲は作り直さない() async throws {
        let store = MunicipalityPuzzleStore()
        let point = CLLocationCoordinate2D(latitude: 35.681, longitude: 139.767)
        let tokyo = MKCoordinateRegion(center: point, latitudinalMeters: 35_000, longitudinalMeters: 23_000)
        store.showRegion(tokyo, scale: nil)
        await store.waitForBoundaryLoad()
        let first = try #require(store.municipalityPieces.first)
        let area = try #require(store.area(at: point))
        #expect(store.retainedGeometryCount > 0)
        await store.releaseUnusedMemory()
        #expect(store.retainedGeometryCount == 0)
        store.showRegion(tokyo, scale: nil)
        await store.waitForBoundaryLoad()
        #expect(store.retainedGeometryCount == 0)
        #expect(store.municipalityPieces.first?.polygon === first.polygon)
        #expect(store.area(at: point)?.code == area.code)
        store.setDisplayMode(.prefecturesOnly)
        await store.waitForBoundaryLoad()
        #expect(!store.prefectureAreas.isEmpty)
        #expect(store.municipalityPieces.isEmpty)
    }

    @Test func 同じ縮尺で遠くへ移動しても描画用の形を無制限に残さない() async {
        let store = MunicipalityPuzzleStore()
        for (lat, lon) in [(35.68,139.76), (35.01,135.76), (33.59,130.40), (43.06,141.35), (35.68,139.76)] {
            let region = MKCoordinateRegion(center: .init(latitude: lat, longitude: lon),
                                            latitudinalMeters: 150_000, longitudinalMeters: 95_000)
            store.showRegion(region, scale: nil)
            await store.waitForBoundaryLoad()
            #expect(!store.municipalityPieces.isEmpty)
            let pieces = store.municipalityPieces.count + store.designatedCityOutlines.count
            let lines = store.prefectureBorders.count + store.municipalityMeshLines.count + 2 * store.frameLines.count
            let strokes = store.municipalityPieceStrokes.values.reduce(0) { $0 + $1.count }
            #expect(store.retainedGeometryCount <= pieces + lines + strokes + 3 * MunicipalityPuzzleStore.offscreenAllowance)
        }
    }
    #endif
}

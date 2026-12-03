import CoreLocation
import Testing
@testable import WAGhack

/// 重なる辺は優先の高い線だけで1回描く(1.8.0 (27))ための区切りの仕様。
///
/// 見本の地形(緯度・経度の格子):
/// ```
/// (0,2)───(1,2)───(2,2)
///   │  区A  │  区B  │       区A・区Bは同じ政令市「市」の区。区Cは市の外の町。
/// (0,1)───(1,1)───(2,1)     左端(経度0)は県境。
///   │  町C(経度0〜2)  │
/// (0,0)───────────(2,0)
/// ```
struct BoundaryFrameNetworkTests {
    private func c(_ x: Double, _ y: Double) -> CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: y, longitude: x)
    }

    private func polygon(_ ring: [CLLocationCoordinate2D]) -> BoundaryPolygon {
        BoundaryPolygon(exterior: ring, holes: [], boundingBox: GeoBoundingBox(enclosing: ring)!)
    }

    private func area(_ code: String, _ ring: [CLLocationCoordinate2D]) -> AdministrativeBoundary {
        AdministrativeBoundary(code: code, name: code, prefectureCode: "14", polygons: [polygon(ring)])
    }

    private func line(_ id: String, _ coordinates: [CLLocationCoordinate2D]) -> BoundaryLine {
        BoundaryLine(id: id, kind: .border, coordinates: coordinates, boundingBox: GeoBoundingBox(enclosing: coordinates)!)
    }

    private var wardA: AdministrativeBoundary { area("A", [c(0, 1), c(1, 1), c(1, 2), c(0, 2), c(0, 1)]) }
    private var wardB: AdministrativeBoundary { area("B", [c(1, 1), c(2, 1), c(2, 2), c(1, 2), c(1, 1)]) }
    private var townC: AdministrativeBoundary { area("C", [c(0, 0), c(2, 0), c(2, 1), c(1, 1), c(0, 1), c(0, 0)]) }
    private var prefectureBorder: BoundaryLine { line("pref", [c(0, 0), c(0, 1), c(0, 2)]) }
    private var city: AdministrativeBoundary {
        AdministrativeBoundary(
            code: "市", name: "市", prefectureCode: "14",
            polygons: DesignatedCityOutline.rings(of: wardA.polygons + wardB.polygons)
        )
    }

    private var network: BoundaryFrameNetwork {
        BoundaryFrameNetwork(prefectureLines: [prefectureBorder], areas: [wardA, wardB, townC], frames: [city])
    }

    @Test func 市の外周は県境と重なる辺を抜いて描く() {
        let chains = network.frameChains(of: city)
        let edges = Set(chains.flatMap { BoundaryEdgeKey.edges(of: $0.chain.coordinates) })

        #expect(chains.count == 1)
        #expect(!edges.contains(BoundaryEdgeKey(BoundaryVertexKey(c(0, 1)), BoundaryVertexKey(c(0, 2)))))
        #expect(edges.contains(BoundaryEdgeKey(BoundaryVertexKey(c(0, 1)), BoundaryVertexKey(c(1, 1)))))
        #expect(chains.first?.chain.label == ["市"])
    }

    @Test func 網目は市の外周に乗る辺を抜き区どうしの境だけ残す() {
        // 網目(県内の境)は 町Cとの境(経度0〜2の緯度1) と 区Aと区Bの境(経度1)。
        let mesh = line("mesh", [c(0, 1), c(1, 1), c(2, 1), c(1, 1), c(1, 2)])
        let chains = network.meshChains(of: mesh)

        #expect(chains.map(\.coordinates.count) == [2])
        #expect(Set(BoundaryEdgeKey.edges(of: chains[0].coordinates)) == [BoundaryEdgeKey(BoundaryVertexKey(c(1, 1)), BoundaryVertexKey(c(1, 2)))])
    }

    @Test func 区の線は県境を抜き市の外周に乗る区間を持ち主つきで分ける() throws {
        let chains = try #require(network.pieceChains(of: wardA.polygons[0]))
        let onFrame = chains.filter { $0.chain.label == ["市"] }
        let inside = chains.filter { $0.chain.label.isEmpty }

        // 区Aの4辺: 県境(抜く)・町Cとの境(市の外周)・区Bとの境(内側)・上辺(市の外周)。
        #expect(chains.allSatisfy { chain in
            !BoundaryEdgeKey.edges(of: chain.chain.coordinates).contains(BoundaryEdgeKey(BoundaryVertexKey(c(0, 1)), BoundaryVertexKey(c(0, 2))))
        })
        #expect(onFrame.count == 2)
        #expect(inside.count == 1)
    }

    @Test func 県境にも外周にも面さない区は区切らない() {
        let innerNetwork = BoundaryFrameNetwork(prefectureLines: [], areas: [wardB], frames: [])

        #expect(innerNetwork.pieceChains(of: wardB.polygons[0]) == nil)
    }

    @Test func 県境は面する都道府県を持ち主にする() {
        let chains = network.prefectureChains(of: prefectureBorder)

        #expect(chains.count == 1)
        #expect(chains.first?.label == ["14"])
    }

    /// 区A・区Bを東京23区とみなした表(1.8.0 (30))。左端の県境(経度0)の上半分が23区の外周に乗る。
    private var tokyoNetwork: (network: BoundaryFrameNetwork, wards: AdministrativeBoundary) {
        let wards = AdministrativeBoundary(
            code: TokyoSpecialWards.key, name: TokyoSpecialWards.name, prefectureCode: "13",
            polygons: DesignatedCityOutline.rings(of: wardA.polygons + wardB.polygons)
        )
        return (BoundaryFrameNetwork(prefectureLines: [prefectureBorder], areas: [wardA, wardB, townC], frames: [wards]), wards)
    }

    @Test func 二十三区の外周は県境に乗る辺も印つきの区間で返す() {
        let (network, wards) = tokyoNetwork
        let chains = network.frameChains(of: wards)
        let onPrefectureLine = chains.filter { $0.chain.label.contains(BoundaryFrameNetwork.prefectureLineLabel) }

        #expect(onPrefectureLine.count == 1)
        #expect(onPrefectureLine.first?.chain.label == [TokyoSpecialWards.key, BoundaryFrameNetwork.prefectureLineLabel])
        #expect(Set(onPrefectureLine.flatMap { BoundaryEdgeKey.edges(of: $0.chain.coordinates) })
            == [BoundaryEdgeKey(BoundaryVertexKey(c(0, 1)), BoundaryVertexKey(c(0, 2)))])
        // 残りの外周(町Cとの境・右端・上辺)は印なし。
        #expect(chains.contains { $0.chain.label == [TokyoSpecialWards.key] })
    }

    @Test func 県境は二十三区の外周に乗る区間を二十三区のキーつきで分ける() {
        let chains = tokyoNetwork.network.prefectureChains(of: prefectureBorder)

        // 下半分(町Cの縁)は県だけ、上半分(区Aの縁)は23区のキーも持つ。
        #expect(chains.map(\.label) == [["14"], ["14", TokyoSpecialWards.key]])
    }

    @Test func 政令市の外周は県境に乗る辺を今までどおり抜く() {
        let chains = network.frameChains(of: city)

        #expect(chains.allSatisfy { !$0.chain.label.contains(BoundaryFrameNetwork.prefectureLineLabel) })
    }

    @Test func 輪の継ぎ目をまたぐ同じ持ち主の区間は1つにつなぐ() {
        let ring = [c(0, 0), c(1, 0), c(1, 1), c(0, 1), c(0, 0)]
        // 辺1(1,0)-(1,1)だけ持ち主が違う。辺0と辺2・3は継ぎ目をまたいで1つの区間になる。
        let chains = BoundaryChain.split(ring) { edge in
            edge == BoundaryEdgeKey(BoundaryVertexKey(c(1, 0)), BoundaryVertexKey(c(1, 1))) ? ["x"] : []
        }

        #expect(chains.count == 2)
        #expect(chains.first?.coordinates.count == 4)
        #expect(chains.first?.label == [])
    }
}

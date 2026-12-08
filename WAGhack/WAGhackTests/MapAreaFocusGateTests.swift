import MapKit
import Testing
@testable import WAGhack

@MainActor
struct MapAreaFocusGateTests {
    private let region = MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 35.66, longitude: 139.70),
        span: MKCoordinateSpan(latitudeDelta: 1, longitudeDelta: 1)
    )

    @Test func 準備中でなければ止まった範囲をそのまま読み込ませる() {
        let gate = MapAreaFocusGate()
        #expect(!gate.deferIfPreparing(region, scale: nil))
        #expect(gate.takePending() == nil)
    }

    @Test func 寄せる移動の準備中に止まった範囲は読み込まず移動が止まったら捨てる() {
        let gate = MapAreaFocusGate()
        let request = gate.beginPreparing()
        #expect(gate.deferIfPreparing(region, scale: nil))
        #expect(gate.finishPreparing(request, didMoveCamera: true) == nil)
        // 寄せる移動が止まった通知で読み込む。預かった範囲は使わない。
        #expect(!gate.deferIfPreparing(region, scale: nil))
        #expect(gate.takePending() == nil)
    }

    @Test func 寄せる移動を始めなかったら預かった範囲を返す() {
        let gate = MapAreaFocusGate()
        let request = gate.beginPreparing()
        #expect(gate.deferIfPreparing(region, scale: nil))
        #expect(gate.finishPreparing(request, didMoveCamera: false)?.region.center.latitude == 35.66)
        #expect(gate.takePending() == nil)
    }

    @Test func 移動を始めても止まった通知が来なければ後から取り出せる() {
        let gate = MapAreaFocusGate()
        let request = gate.beginPreparing()
        _ = gate.deferIfPreparing(region, scale: nil)
        #expect(gate.finishPreparing(request, didMoveCamera: true) == nil)
        #expect(gate.takePending() != nil)
        #expect(gate.takePending() == nil)
    }

    @Test func 古い依頼の後始末は新しい依頼の準備を終わらせない() {
        let gate = MapAreaFocusGate()
        let old = gate.beginPreparing()
        let new = gate.beginPreparing()
        #expect(gate.finishPreparing(old, didMoveCamera: false) == nil)
        #expect(gate.deferIfPreparing(region, scale: nil))
        #expect(gate.takePending() == nil)
        #expect(gate.finishPreparing(new, didMoveCamera: false) != nil)
    }
}

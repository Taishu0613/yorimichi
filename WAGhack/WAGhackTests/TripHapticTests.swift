import CoreHaptics
import Foundation
import Testing
@testable import WAGhack

struct TripHapticTests {
    @Test func 振動終了時に内部キューから呼ばれても停止を返す() async {
        // シミュレータでは触覚エンジンを利用できないため、実際に渡す完了処理を直接呼ぶ。
        let stopped = await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                dispatchPrecondition(condition: .notOnQueue(.main))
                let finished = TripHaptic.playbackFinished
                let success = finished(nil)
                let interrupted = finished(CocoaError(.userCancelled))
                continuation.resume(returning: success == .stopEngine && interrupted == .stopEngine)
            }
        }
        #expect(stopped)
    }
}

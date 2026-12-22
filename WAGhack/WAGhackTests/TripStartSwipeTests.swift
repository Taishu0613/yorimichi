import CoreGraphics
import Testing
@testable import WAGhack

@MainActor
struct TripStartSwipeTests {
    private let up = CGSize(width: 0, height: -48)

    @Test func 長押しして上に動かし離した時だけ一度開始する() {
        var swipe = TripStartSwipe()
        let hold = swipe.handle(.began(.zero))
        #expect(!hold && swipe.isHolding && !swipe.isReady)
        let move = swipe.handle(.moved(up))
        #expect(!move && swipe.isReady)
        let start = swipe.handle(.ended(up))
        #expect(start && !swipe.isHolding && !swipe.isReady)
        let duplicate = swipe.handle(.ended(up))
        #expect(!duplicate)
    }

    @Test func 指を戻すか横に外して離すと取り消せる() {
        for offset in [CGSize.zero, CGSize(width: 0, height: -47), CGSize(width: -49, height: -80)] {
            var swipe = TripStartSwipe()
            swipe.handle(.began(.zero))
            swipe.handle(.moved(up))
            swipe.handle(.moved(offset))
            #expect(!swipe.isReady)
            let start = swipe.handle(.ended(offset))
            #expect(!start && !swipe.isHolding)
        }
    }

    @Test func 中断後の移動や指離しは無視する() {
        var swipe = TripStartSwipe()
        swipe.handle(.began(.zero))
        swipe.handle(.moved(up))
        swipe.handle(.cancelled)
        swipe.handle(.moved(up))
        #expect(!swipe.isReady && !swipe.isHolding)
        let start = swipe.handle(.ended(up))
        #expect(!start)
    }

    @Test func 指に追従し枠に吸着してから下へ戻せる() {
        var swipe = TripStartSwipe()
        swipe.handle(.began(.zero))
        swipe.handle(.moved(CGSize(width: 0, height: -27)))
        #expect(swipe.lift == 27 && !swipe.isReady)
        swipe.handle(.moved(up))
        #expect(swipe.lift == TripStartSwipe.socketHeight && swipe.isReady)
        swipe.handle(.moved(CGSize(width: 0, height: -30)))
        #expect(swipe.lift == 30 && !swipe.isReady)
        swipe.handle(.moved(CGSize(width: 60, height: -60)))
        #expect(swipe.lift == 0 && !swipe.isReady)
        swipe.handle(.cancelled)
        #expect(swipe.lift == 0 && !swipe.isHolding)
    }

    @Test func 短く動かさず離した時だけタップとして案内する() {
        #expect(TripStartSwipe.isTap(duration: 0.1, offset: .zero))
        #expect(!TripStartSwipe.isTap(duration: 0.5, offset: .zero))
        #expect(!TripStartSwipe.isTap(duration: 0.1, offset: up))
    }
}

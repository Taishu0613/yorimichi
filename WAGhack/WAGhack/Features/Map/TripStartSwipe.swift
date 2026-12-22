import CoreGraphics

/// 長押し成立後、指を離した位置でだけ開始を決める。上げた指を戻せば取り消せる。
struct TripStartSwipe {
    private(set) var isHolding = false
    private(set) var isReady = false

    static let socketHeight: CGFloat = 68
    private(set) var lift: CGFloat = 0

    /// 長押しになる前に、ほとんど動かさず離したか。
    static func isTap(duration: Double, offset: CGSize) -> Bool {
        duration < MapLongPressGesture.minimumPressDuration && hypot(offset.width, offset.height) < 10
    }

    private static func canStart(_ offset: CGSize) -> Bool {
        offset.height <= -48 && abs(offset.width) <= 48
    }

    @discardableResult
    mutating func handle(_ event: MapLongPressGesture.Event) -> Bool {
        switch event {
        case .began:
            isHolding = true
            isReady = false
            lift = 0
        case .moved(let offset):
            guard isHolding else { return false }
            isReady = Self.canStart(offset)
            lift = isReady ? Self.socketHeight : (abs(offset.width) <= 48 ? min(48, max(0, -offset.height)) : 0)
        case .ended(let offset):
            let start = isHolding && Self.canStart(offset)
            self = TripStartSwipe()
            return start
        case .cancelled:
            self = TripStartSwipe()
        }
        return false
    }
}

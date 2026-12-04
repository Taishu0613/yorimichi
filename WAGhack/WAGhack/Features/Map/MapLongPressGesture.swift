import SwiftUI
import UIKit

/// 地図の長押しと、長押しのまま指を動かした量を受け取るジェスチャー。
/// 区域名の吹き出しと、区域を浮かせて上へスワイプすると詳細を開く操作(`MapScreen.handleMapLongPress`)に使う。
///
/// SwiftUIの`onTapGesture`を`Map`に付けると、タップをSwiftUI側が取ってしまいピン(Marker)を選べなくなった
/// (1.7.2 (14)で発生)。`LongPressGesture`は押した位置を返さないため、UIKitの長押しの認識器を
/// `UIGestureRecognizerRepresentable`で付け、地図自身のジェスチャー(タップでの選択・ドラッグ・ピンチ)と同時に認識させる。
/// 長押しが成立した後に指を動かしても地図が動かないよう、止める側(`MapScreen`)が地図の操作を一時的に切る。
struct MapLongPressGesture: UIGestureRecognizerRepresentable {
    /// 長押しの段階。位置・移動量はどちらも地図のビューの座標(pt)。
    enum Event {
        /// 長押しが成立した。押した位置を渡す。
        case began(CGPoint)
        /// 押したまま指を動かした。成立した位置からの移動量を渡す。
        case moved(CGSize)
        /// 指を離した。成立した位置からの最終的な移動量を渡す。
        case ended(CGSize)
        /// 電話の着信などで長押しが打ち切られた。
        case cancelled
    }

    /// 長押しと判定するまでの時間。1.8.0 (30)で0.8秒にし、(34)で0.6秒、1.8.1 (3)で0.4秒に縮めた(どれもユーザーの指定)。
    /// UIKitの既定(0.5秒)より短いが、成立する前に指が`allowableMovement`(既定10pt)より動けば長押しは失敗するので、
    /// 地図のドラッグ・ピンチは今までどおり地図が受ける。ピンのタップ選択は0.4秒より十分短いので重ならない。
    /// 政令市・23区を区に切り替える押し続けの時間(`DesignatedCityPressPolicy.narrowingDelay`、1.2秒)は、ここで長押しが成立してから数える。
    private static let minimumPressDuration: TimeInterval = 0.4

    let action: (Event) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = Self.minimumPressDuration
        // 長押しが成立しても、地図に届いているタッチを取り消さない(ピンのタップ選択などを妨げないように)。
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let location = context.converter.localLocation
        switch recognizer.state {
        case .began:
            context.coordinator.startLocation = location
            action(.began(location))
        case .changed:
            action(.moved(context.coordinator.translation(to: location)))
        case .ended:
            action(.ended(context.coordinator.translation(to: location)))
        case .cancelled, .failed:
            action(.cancelled)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        /// 長押しが成立した位置。移動量はここから数える(押し始めではなく、浮かせた瞬間の指の位置を基準にする)。
        var startLocation: CGPoint = .zero

        func translation(to location: CGPoint) -> CGSize {
            CGSize(width: location.x - startLocation.x, height: location.y - startLocation.y)
        }

        /// 地図自身のジェスチャーを止めないよう、ほかの認識器と常に同時に認識させる。
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

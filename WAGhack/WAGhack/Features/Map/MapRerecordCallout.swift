import SwiftUI

/// 再記録した場所のピンの上に一時的に出す吹き出し。地図の`Annotation`として、下端をピンの座標に合わせて置く。
/// 表示の開始・終了はMapScreenが決め、ここは出現の演出と、`isDismissing`での透明化だけを持つ。
struct MapRerecordCallout: View {
    let placeName: String
    /// 消し始めたか。Map内のAnnotationは取り除く時のtransitionが効かない見込みのため、
    /// 取り除く前にこれで透明にしておく。
    let isDismissing: Bool

    @State private var hasAppeared = false
    @State private var hasRingFinished = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// MapKit標準のMarker(バルーン)の高さの目安(未計測)。吹き出しを座標に置くと同じ座標のMarkerに
    /// 重なるため、この分の透明な空きを下に置いてMarkerの真上に持ち上げる。ずれて見えたらここを調整する。
    private static let markerHeight: CGFloat = 44

    private var ringScale: CGFloat {
        guard !reduceMotion else { return 1 }
        return hasRingFinished ? 1.5 : 0.3
    }

    private var ringOpacity: Double {
        if hasRingFinished { return 0 }
        // Reduce Motion時は広げずに、薄く出してから消すだけにする。
        if reduceMotion { return hasAppeared ? 0.4 : 0 }
        return 0.8
    }

    var body: some View {
        VStack(spacing: 2) {
            // Marker下の標準タイトルと同じ名前が並ぶため、名前だけでは何が起きたかが伝わらない。
            // 「〇〇を記録しました」と文で出し、再記録ボタンと同じアイコンを添えて結果として読めるようにする。
            Label("\(placeName)を記録しました", systemImage: "arrow.clockwise")
                .font(.footnote.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                // 現在地バッジ(MapCurrentLocationBadge)と同じガラスのピルにそろえる。
                .glassEffect(.regular, in: Capsule())
                .scaleEffect(hasAppeared || reduceMotion ? 1 : 0.85, anchor: .bottom)
                .opacity(hasAppeared ? 1 : 0)
            Color.clear
                .frame(width: Self.markerHeight, height: Self.markerHeight)
                // 空きの中心(=ピンの頭のあたり)から、線だけのリングを1回だけ広げる。
                .overlay {
                    Circle()
                        .stroke(Color.teal, lineWidth: 2)
                        .scaleEffect(ringScale)
                        .opacity(ringOpacity)
                }
        }
        .opacity(isDismissing ? 0 : 1)
        // 親のwithAnimationのトランザクションがMap内のAnnotationまで届くとは限らないため、ここでも付ける。
        .animation(.easeOut(duration: 0.2), value: isDismissing)
        // 透明な空きがMarkerに重なるため、タップを奪ってピンを選べなくならないようにする。
        .allowsHitTesting(false)
        // 読み上げはMapScreenが保存完了時に1回だけ行うため、ここでは重ねない。
        .accessibilityHidden(true)
        .task {
            await playEntranceAnimation()
        }
    }

    private func playEntranceAnimation() async {
        guard reduceMotion else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { hasAppeared = true }
            withAnimation(.easeOut(duration: 0.8)) { hasRingFinished = true }
            return
        }
        withAnimation(.easeOut(duration: 0.2)) { hasAppeared = true }
        do {
            try await Task.sleep(for: .milliseconds(600))
        } catch {
            // 吹き出しごと取り除かれて中断された。消す相手が無いので何もしない。
            return
        }
        withAnimation(.easeOut(duration: 0.4)) { hasRingFinished = true }
    }
}

import SwiftUI

/// 慣れた頃の案内(`LaterTipGate`)を、フッターのすぐ上にふわっと出すカード。
///
/// 出るときは、ぼかしと少し下からの浮き上がりを重ねて柔らかく出し、出ている間はゆっくり上下に漂わせる。
/// 左の小さな絵で操作の動きを繰り返し見せる。動きを減らす設定では、ぼかしと透明度の変化だけにする。
struct LaterTipCard: View {
    let tip: LaterTipGate.Tip
    let close: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false

    var body: some View {
        HStack(spacing: 12) {
            LaterTipDemo(tip: tip)
                .frame(width: 48, height: 48)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(tip.title)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Pop.ink)
                Text(tip.message)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Pop.muted)
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Pop.muted)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("案内を閉じる")
        }
        .padding(.vertical, 8)
        .padding(.leading, 12)
        .padding(.trailing, 4)
        .frame(maxWidth: 520)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .phaseAnimator([CGFloat(0), -3]) { content, y in
            content.offset(y: reduceMotion || !isVisible ? 0 : y)
        } animation: { _ in .easeInOut(duration: 1.6) }
        .opacity(isVisible ? 1 : 0)
        .blur(radius: isVisible ? 0 : 8)
        .scaleEffect(isVisible || reduceMotion ? 1 : 0.94, anchor: .bottom)
        .offset(y: isVisible || reduceMotion ? 0 : 18)
        .accessibilityElement(children: .combine)
        .onAppear {
            withAnimation(reduceMotion ? .easeOut(duration: 0.4) : .spring(duration: 0.8, bounce: 0.12)) {
                isVisible = true
            }
            AccessibilityNotification.Announcement("\(tip.title)。\(tip.message)").post()
        }
    }
}

/// 案内する操作の小さな絵。街の形を指で押して浮かせる(長押し)、浮かせたまま上へ運ぶ(スワイプ)を繰り返す。
private struct LaterTipDemo: View {
    let tip: LaterTipGate.Tip
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Step: CaseIterable {
        case rest, press, lift, carry
    }

    private var steps: [Step] {
        tip == .liftArea ? [.rest, .press, .lift, .lift] : [.rest, .lift, .carry, .rest]
    }

    var body: some View {
        if reduceMotion {
            frame(at: .lift)
        } else {
            PhaseAnimator(steps) { step in
                frame(at: step)
            } animation: { step in
                switch step {
                case .rest: .easeOut(duration: 0.5)
                case .press: .easeInOut(duration: 0.35)
                case .lift: .spring(duration: 0.55, bounce: 0.3)
                case .carry: .easeInOut(duration: 0.6)
                }
            }
        }
    }

    private func frame(at step: Step) -> some View {
        let lifted = step == .lift || step == .carry
        let rise: CGFloat = step == .carry ? -14 : lifted ? -4 : 0
        return ZStack {
            Circle().fill(Pop.themeSoft.opacity(0.35))
            Image(systemName: "seal.fill")
                .font(.system(size: 22))
                .foregroundStyle(Pop.theme)
                .scaleEffect(lifted ? 1.15 : 1)
                .shadow(color: .black.opacity(lifted ? 0.25 : 0), radius: lifted ? 4 : 0, y: lifted ? 3 : 0)
                .offset(y: rise)
                .opacity(step == .carry ? 0.6 : 1)
            Circle()
                .fill(.white.opacity(0.85))
                .overlay { Circle().strokeBorder(Pop.ink.opacity(0.35), lineWidth: 1) }
                .frame(width: step == .press ? 14 : 16, height: step == .press ? 14 : 16)
                .offset(x: 6, y: 10 + rise)
                .opacity(step == .rest ? 0 : 1)
        }
    }
}

#Preview {
    VStack(spacing: 20) {
        LaterTipCard(tip: .liftArea, close: {})
        LaterTipCard(tip: .swipeUp, close: {})
    }
    .padding()
    .background(Color.gray.opacity(0.2))
}

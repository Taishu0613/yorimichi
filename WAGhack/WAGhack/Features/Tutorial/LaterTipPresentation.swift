import SwiftUI

/// 地図に慣れた頃の案内(`LaterTipGate`)を、落ち着いた時にフッターの上へ出して、しばらくしたら消す。
/// 出す・消すの判断はここで持ち、`MapScreen`は落ち着いているか・操作をしたかだけを渡す。
struct LaterTipPresentation: ViewModifier {
    let gate: LaterTipGate
    /// バッジ・節目の知らせなどが出ておらず、地図だけが見えている時。
    let canPresent: Bool
    let visitedMunicipalityCount: Int
    let hiddenGestureLevel: Int
    /// フッターの上に出すための下の余白。
    let bottomPadding: CGFloat

    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOverEnabled

    private struct Trigger: Equatable {
        let canPresent: Bool
        let next: LaterTipGate.Tip?
    }

    private var next: LaterTipGate.Tip? {
        gate.nextTip(visitedMunicipalityCount: visitedMunicipalityCount, hiddenGestureLevel: hiddenGestureLevel)
    }

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .bottom) {
                if let tip = gate.shown {
                    LaterTipCard(tip: tip) {
                        withAnimation(.easeOut(duration: 0.3)) { gate.markDone(tip) }
                    }
                    .id(tip)
                    .padding(.horizontal, 16)
                    .padding(.bottom, bottomPadding)
                    // 消えるときも、出たときと同じくぼかしながらふわっと消す。
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition(.blurReplace).combined(with: .offset(y: 10)))
                }
            }
            .onChange(of: scenePhase, initial: true) { _, phase in
                if phase == .active { gate.noteAppOpened() }
            }
            // 長押しを見つけたら、出ている長押しの案内はその場で下げる。
            .onChange(of: hiddenGestureLevel) { _, level in
                if level > 0 { withAnimation(.easeOut(duration: 0.3)) { gate.markDone(.liftArea) } }
            }
            .task(id: Trigger(canPresent: canPresent && scenePhase == .active, next: gate.shown == nil ? next : nil)) {
                guard canPresent, scenePhase == .active, gate.shown == nil, let next else { return }
                do { try await Task.sleep(for: LaterTipGate.entranceDelay) } catch { return }
                gate.show(next)
            }
            .task(id: gate.shown) {
                guard let tip = gate.shown, !voiceOverEnabled else { return }
                do { try await Task.sleep(for: LaterTipGate.displayDuration) } catch { return }
                guard gate.shown == tip else { return }
                withAnimation(.easeInOut(duration: 0.6)) { gate.hide() }
            }
            // 他の知らせやシートが出たら、案内は譲って下げる(別の日にまた出せる)。
            .onChange(of: canPresent) { _, can in
                if !can, gate.shown != nil { withAnimation(.easeOut(duration: 0.25)) { gate.hide() } }
            }
    }
}

extension View {
    func laterTips(
        _ gate: LaterTipGate, canPresent: Bool, visitedMunicipalityCount: Int, hiddenGestureLevel: Int,
        bottomPadding: CGFloat
    ) -> some View {
        modifier(LaterTipPresentation(
            gate: gate, canPresent: canPresent, visitedMunicipalityCount: visitedMunicipalityCount,
            hiddenGestureLevel: hiddenGestureLevel, bottomPadding: bottomPadding
        ))
    }
}

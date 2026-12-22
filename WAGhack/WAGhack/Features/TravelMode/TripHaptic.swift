import CoreHaptics
import UIKit

/// 旅行ボタンを明示的に押したときだけ、低く長めの振動を1回返す。
@MainActor
enum TripHaptic {
    private static var engine: CHHapticEngine?
    private static var busy = false

    static func play() {
        guard !busy else { return }
        busy = true
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            fallback()
            return
        }
        do {
            // BGMや他アプリの音楽のために、オーディオセッションは変更しない。
            let current = try CHHapticEngine()
            current.playsHapticsOnly = true
            current.isAutoShutdownEnabled = true
            engine = current
            current.start { @Sendable error in
                let started = error == nil
                Task { @MainActor in
                    guard started else { fallback(); return }
                    playPattern()
                }
            }
        } catch {
            fallback()
        }
    }

    private static func playPattern() {
        guard let engine else { fallback(); return }
        do {
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.85),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22)
                ],
                relativeTime: 0,
                duration: 0.4
            )
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            engine.notifyWhenPlayersFinished(finishedHandler: playbackFinished)
        } catch {
            fallback()
        }
    }

    // Core Haptics は内部キューで呼び出す。MainActor を継承すると、Task を作る前に
    // 実行キューの検査で停止するため、再生状態の片付けだけを MainActor に戻す。
    nonisolated static let playbackFinished: @Sendable (Error?) -> CHHapticEngine.FinishedAction = { _ in
        Task { @MainActor in
            engine = nil
            busy = false
        }
        return .stopEngine
    }

    private static func fallback() {
        engine = nil
        UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            busy = false
        }
    }
}

/// 指を離したら即時停止する。通常のタップ用のエンジンとは寿命を分ける。
@MainActor
final class TripHoldHaptic {
    private var press: UUID?
    private var engine: CHHapticEngine?
    private var player: (any CHHapticAdvancedPatternPlayer)?

    func begin() {
        guard press == nil, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        let id = UUID()
        press = id
        do {
            let current = try CHHapticEngine()
            current.playsHapticsOnly = true
            current.isAutoShutdownEnabled = true
            engine = current

            // 割り込み後は勝手に再開しない。内部キューのコールバックからはIDだけを渡す。
            current.stoppedHandler = { @Sendable [weak self] _ in
                Task { @MainActor in self?.endIfCurrent(id) }
            }
            current.resetHandler = { @Sendable [weak self] in
                Task { @MainActor in self?.endIfCurrent(id) }
            }
            current.start { @Sendable [weak self] error in
                let started = error == nil
                Task { @MainActor in
                    // 起動を待つ間の指離れや次の押下に、古い完了通知が干渉しないようにする。
                    guard let self, self.press == id else { return }
                    guard started else { self.end(); return }
                    self.playLoop(id)
                }
            }
        } catch {
            end()
        }
    }

    private func playLoop(_ id: UUID) {
        guard let engine else { return }
        do {
            let event = CHHapticEvent(
                eventType: .hapticContinuous,
                parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: 0.75),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.22)
                ],
                relativeTime: 0,
                duration: 2
            )
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let loop = try engine.makeAdvancedPlayer(with: pattern)
            loop.loopEnabled = true
            loop.completionHandler = { @Sendable [weak self] _ in
                Task { @MainActor in self?.endIfCurrent(id) }
            }
            player = loop
            try loop.start(atTime: CHHapticTimeImmediate)
        } catch {
            end()
        }
    }

    private func endIfCurrent(_ id: UUID) {
        if press == id { end() }
    }

    func end() {
        press = nil
        try? player?.stop(atTime: CHHapticTimeImmediate)
        player = nil
        engine?.stop(completionHandler: nil)
        engine = nil
    }

    isolated deinit {
        end()
    }
}

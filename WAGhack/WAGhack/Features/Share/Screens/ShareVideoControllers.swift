import AVFoundation
import Observation
import SwiftUI
import UIKit
import os

/// シェア画面で動画を書き出して共有シートを開く(1.8.0 (14))。書き出しの進み具合とキャンセルを持つ。
///
/// シェア画面(`ShareCardSheet`)が持ち、ボタン(`ShareVideoExportButton`)が状態を読む。
@Observable
final class ShareVideoExportController {
    enum State: Equatable {
        case idle
        /// 書き出し中(0〜1)。
        case exporting(Double)
        /// 書き出せなかった。ユーザーに見せる文。
        case failed(String)
    }

    private(set) var state: State = .idle
    private var task: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "ShareVideoExport")

    var isExporting: Bool {
        if case .exporting = state { return true }
        return false
    }

    /// ステッカー(`model`)を描き、`clip`に重ねて書き出し、終えたら共有シートを開く。
    func export(_ model: ShareCardModel, clip: ShareVideoClip) {
        task?.cancel()
        state = .exporting(0)
        task = Task {
            ShareVideoExportIdleTimer.begin()
            defer { ShareVideoExportIdleTimer.end() }
            do {
                guard let sticker = ShareCardRenderer.renderSticker(model, videoSize: clip.displaySize) else {
                    throw ShareVideoExporter.ExportError.cannotCreateSession
                }
                let destination = ShareVideoStorage.newFileURL(pathExtension: "mov")
                try await ShareVideoExporter.export(source: clip.url, timeRange: clip.timeRange, overlay: sticker, to: destination) { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, self.isExporting else { return }
                        self.state = .exporting(fraction)
                    }
                }
                try Task.checkCancellation()
                state = .idle
                ShareCardActivity.present(
                    videoAt: destination, message: model.subject.shareText, title: model.subject.shareTitle, icon: UIImage(cgImage: sticker)
                )
            } catch {
                if Task.isCancelled || error is CancellationError {
                    state = .idle
                } else {
                    logger.error("動画を書き出せませんでした: \(String(describing: error), privacy: .public)")
                    state = .failed(ShareVideoExporter.failureMessage(for: error, fallback: "動画を書き出せませんでした"))
                }
            }
        }
    }

    func cancel() {
        task?.cancel()
        task = nil
        state = .idle
    }
}

/// 動画の書き出し中は自動ロックを止める(1.8.1 (6))。上限を2分にして、4Kの動画を4つ書き出すと数分かかることがあり、
/// その間に画面が消えるとアプリが裏に回って書き出しが止まる(裏では動画の加工にGPUを使えない)ため。
/// 1つの書き出しと、まとめての書き出し(`ShareBatchExportController`)の両方から呼ぶので、数えて最後の1つが終わったら戻す。
/// メインアクターで呼ぶ。
enum ShareVideoExportIdleTimer {
    private static var activeCount = 0

    static func begin() {
        activeCount += 1
        UIApplication.shared.isIdleTimerDisabled = true
    }

    static func end() {
        activeCount = max(activeCount - 1, 0)
        if activeCount == 0 {
            UIApplication.shared.isIdleTimerDisabled = false
        }
    }
}

/// シェア画面のプレビューで、選んだ動画(上限より長ければ使う部分)を音を消してくり返し流す(1.8.0 (14))。
///
/// 1.8.0 (19)から、プレビューの角のボタンで一時停止・再生を切り替えられる(`isPausedByUser`)。
/// アプリを切り替えるとiOSが再生を止めるので、アプリに戻ったら(`scenePhase`が`active`)、一時停止にしていなければ流し直す
/// (`handleScenePhase(_:)`。(18)までは戻っても止まったままだった)。
@Observable
final class ShareVideoPlayback {
    let player = AVQueuePlayer()
    /// ユーザーがプレビューのボタンで一時停止にしたか。別の動画を選んだら戻す(新しい動画は流して見せる)。
    private(set) var isPausedByUser = false
    private var looper: AVPlayerLooper?
    private var current: (url: URL, range: CMTimeRange?)?

    init() {
        // プレビューでは音を出さない(書き出す動画には元の音声がそのまま入る)。
        player.isMuted = true
    }

    /// 動画か使う範囲が変わったときだけ流し直す。使う範囲だけを変えたときは、一時停止にしていればその始まりで止めておく。
    func play(_ clip: ShareVideoClip?) {
        guard let clip else {
            stop()
            return
        }
        if let current, current.url == clip.url, current.range == clip.timeRange { return }
        if current?.url != clip.url { isPausedByUser = false }
        current = (clip.url, clip.timeRange)
        player.removeAllItems()
        let item = AVPlayerItem(url: clip.url)
        looper = AVPlayerLooper(player: player, templateItem: item, timeRange: clip.timeRange ?? .invalid)
        if !isPausedByUser { player.play() }
    }

    /// プレビューのボタンで一時停止・再生を切り替える。
    func setPaused(_ isPaused: Bool) {
        isPausedByUser = isPaused
        guard current != nil else { return }
        if isPaused {
            player.pause()
        } else {
            player.play()
        }
    }

    /// アプリに戻ったとき、一時停止にしていなければ流し直す。
    func handleScenePhase(_ phase: ScenePhase) {
        guard Self.shouldResume(after: phase, hasVideo: current != nil, isPausedByUser: isPausedByUser) else { return }
        player.play()
    }

    /// アプリの状態が変わったときに流し直すか。戻ってきた(`active`)ときだけ、動画があって一時停止にしていなければ流す。
    /// `inactive`(通知センターを下ろした等)・`background`ではiOSが止めるのに任せ、ここでは何もしない。
    static func shouldResume(after phase: ScenePhase, hasVideo: Bool, isPausedByUser: Bool) -> Bool {
        phase == .active && hasVideo && !isPausedByUser
    }

    func stop() {
        player.pause()
        player.removeAllItems()
        looper = nil
        current = nil
        isPausedByUser = false
    }
}

/// 動画を流すだけの面(`AVPlayerLayer`)。プレビューにだけ使う(書き出す画像には入らない)。
struct ShareVideoPlayerView: UIViewRepresentable {
    let player: AVPlayer

    func makeUIView(context: Context) -> PlayerView {
        let view = PlayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.playerLayer.player = player
        return view
    }

    func updateUIView(_ uiView: PlayerView, context: Context) {
        uiView.playerLayer.player = player
    }

    final class PlayerView: UIView {
        override class var layerClass: AnyClass { AVPlayerLayer.self }
        // `layerClass`で作った層なので、いつもAVPlayerLayer。
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }
}

/// 動画を書き出してシェアするボタン。書き出し中は進み具合とキャンセル、失敗したら案内を出す。
struct ShareVideoExportButton: View {
    let state: ShareVideoExportController.State
    let isReady: Bool
    let onExport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if case .exporting(let fraction) = state {
                HStack(spacing: 12) {
                    ProgressView(value: fraction) {
                        Text("動画を書き出しています")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Pop.ink)
                    }
                    .tint(Pop.theme)
                    Button("キャンセル", role: .cancel, action: onCancel)
                        .buttonStyle(.bordered)
                        .tint(Pop.muted)
                }
            } else {
                Button(action: onExport) {
                    Label("動画をシェアする", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .popPrimaryButton()
                .disabled(!isReady)
            }
            if case .failed(let message) = state {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

/// 上限(`ShareVideoClip.maximumSeconds`)より長い動画で、使う部分の始まりを選ぶ細いスライダー(1.8.0 (14))。プレビューのすぐ下に置く。
struct ShareVideoRangeSlider: View {
    @Binding var clip: ShareVideoClip
    /// 指を離したとき(プレビューを流し直す)。
    let onCommit: () -> Void

    @State private var start: Double = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Slider(value: $start, in: 0...clip.latestStartSeconds) { isEditing in
                guard !isEditing else { return }
                clip.startSeconds = start
                onCommit()
            }
            .controlSize(.mini)
            .tint(Pop.theme)
            Text("使う\(ShareVideoClip.maximumDurationText): \(Self.timeText(start))〜\(Self.timeText(start + ShareVideoClip.maximumSeconds))")
                .font(.caption.weight(.bold))
                .foregroundStyle(Pop.muted)
                .monospacedDigit()
        }
        .onAppear { start = clip.startSeconds }
        .onChange(of: clip.url) { start = clip.startSeconds }
    }

    /// 「1:05」。
    static func timeText(_ seconds: Double) -> String {
        let total = Int(seconds.rounded())
        return "\(total / 60):\(String(format: "%02d", total % 60))"
    }
}

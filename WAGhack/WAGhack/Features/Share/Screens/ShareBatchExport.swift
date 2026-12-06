import AVFoundation
import Observation
import SwiftUI
import UIKit
import os

/// まとめて書き出す1つ分(1.8.0 (25))。写真なら`model`をそのまま画像に、動画なら`model`をステッカーにして`clip`に重ねる。
struct ShareBatchExportPage {
    let model: ShareCardModel
    let clip: ShareVideoClip?
}

/// 書き出したもの1つ。
enum ShareExportedFile {
    case image(UIImage)
    case video(URL)
}

/// 写真・動画をまとめて書き出す(1.8.0 (25))。
///
/// 1つずつ順に書き出す。動画を4つ選んでも、同時に持つのは書き出し中の1つ分の動画とステッカーだけにして、メモリが跳ねないようにする。
/// 写真は1つの写真のシェアと同じ画像(`ShareCardRenderer.render`)、動画は1つの動画のシェアと同じ書き出し(元の画質・解像度・音声のまま)。
enum ShareBatchExporter {
    /// - Parameter progress: 書き出し中のものの番号(0から)と、その中の進み具合(0〜1)。メインアクターで呼ぶ。
    static func export(
        _ pages: [ShareBatchExportPage], progress: @escaping @MainActor (_ index: Int, _ fraction: Double) -> Void
    ) async throws -> [ShareExportedFile] {
        var files: [ShareExportedFile] = []
        for (index, page) in pages.enumerated() {
            try Task.checkCancellation()
            progress(index, 0)
            if let clip = page.clip {
                guard let sticker = ShareCardRenderer.renderSticker(page.model, videoSize: clip.displaySize) else {
                    throw ShareVideoExporter.ExportError.cannotCreateSession
                }
                let destination = ShareVideoStorage.newFileURL(pathExtension: "mov")
                try await ShareVideoExporter.export(source: clip.url, timeRange: clip.timeRange, overlay: sticker, to: destination) { fraction in
                    Task { @MainActor in progress(index, fraction) }
                }
                files.append(.video(destination))
            } else {
                guard let rendered = ShareCardRenderer.render(page.model) else {
                    throw ShareVideoExporter.ExportError.cannotCreateSession
                }
                files.append(.image(rendered.image))
            }
            progress(index, 1)
        }
        return files
    }
}

/// まとめて書き出して共有シートを1つ開く(1.8.0 (25))。書き出しの進み具合(何番目か)とキャンセルを持つ。
///
/// シェア画面(`ShareCardSheet`)が持ち、ボタン(`ShareBatchExportButton`)が状態を読む。2つ以上を敷いたときだけ使い、
/// 1つのときは(24)までと同じ(写真は`ShareCardShareButton`、動画は`ShareVideoExportController`)。
@Observable
final class ShareBatchExportController {
    enum State: Equatable {
        case idle
        /// `index`番目(0から)を書き出し中。`fraction`はその中の進み具合(0〜1)。
        case exporting(index: Int, count: Int, fraction: Double)
        /// 書き出せなかった。ユーザーに見せる文。
        case failed(String)
    }

    private(set) var state: State = .idle
    private var task: Task<Void, Never>?
    private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "ShareBatchExport")

    var isExporting: Bool {
        if case .exporting = state { return true }
        return false
    }

    func export(_ pages: [ShareBatchExportPage], message: String, title: String) {
        task?.cancel()
        let count = pages.count
        state = .exporting(index: 0, count: count, fraction: 0)
        task = Task {
            // 写真だけのときは一瞬で終わるので、動画を含むときだけ自動ロックを止める。
            let includesVideo = pages.contains { $0.clip != nil }
            if includesVideo { ShareVideoExportIdleTimer.begin() }
            defer { if includesVideo { ShareVideoExportIdleTimer.end() } }
            do {
                let files = try await ShareBatchExporter.export(pages) { [weak self] index, fraction in
                    guard let self, self.isExporting else { return }
                    self.state = .exporting(index: index, count: count, fraction: fraction)
                }
                try Task.checkCancellation()
                state = .idle
                ShareCardActivity.present(files: files, message: message, title: title)
            } catch {
                if Task.isCancelled || error is CancellationError {
                    state = .idle
                } else {
                    logger.error("まとめて書き出せませんでした: \(String(describing: error), privacy: .public)")
                    state = .failed(ShareVideoExporter.failureMessage(for: error, fallback: "書き出せませんでした"))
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

/// まとめてシェアするボタン。書き出し中は「2/4」と進み具合・キャンセル、失敗したら案内を出す(`ShareVideoExportButton`と同じ形)。
struct ShareBatchExportButton: View {
    let state: ShareBatchExportController.State
    let count: Int
    let isReady: Bool
    let onExport: () -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            if case .exporting(let index, let total, let fraction) = state {
                HStack(spacing: 12) {
                    // 全体の進み具合(終えた数＋書き出し中の進み具合)。
                    ProgressView(value: (Double(index) + fraction) / Double(max(total, 1))) {
                        Text("書き出しています \(index + 1)/\(total)")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(Pop.ink)
                            .monospacedDigit()
                    }
                    .tint(Pop.theme)
                    Button("キャンセル", role: .cancel, action: onCancel)
                        .buttonStyle(.bordered)
                        .tint(Pop.muted)
                }
            } else {
                Button(action: onExport) {
                    Label("\(count)つまとめてシェアする", systemImage: "square.and.arrow.up")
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

/// 動画の1コマ目の小さな画像(1.8.0 (25))。プレビューで、めくって見ていないページの動画の代わりに出す(流すのは見ているページだけ)。
enum ShareVideoPoster {
    /// 作れなければnil(そのページは黒い地にステッカーだけを出す)。
    static func make(for clip: ShareVideoClip) async -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: clip.url))
        generator.appliesPreferredTrackTransform = true
        // プレビューの大きさ(幅350pt前後)に足りれば十分。
        generator.maximumSize = CGSize(width: 1080, height: 1080)
        let time = clip.timeRange?.start ?? .zero
        do {
            let (image, _) = try await generator.image(at: time)
            return UIImage(cgImage: image)
        } catch {
            return nil
        }
    }
}

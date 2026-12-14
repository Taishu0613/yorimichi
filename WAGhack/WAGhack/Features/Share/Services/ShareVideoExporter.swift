import AVFoundation
import CoreGraphics
import CoreTransferable
import Foundation
import CoreImage
import UniformTypeIdentifiers

/// ストーリーズ向けに、動画にカードのステッカーを重ねて書き出す(1.8.0 (14))。
///
/// 「動画の画質は落とさないでほしい」との声から、元の動画の解像度・フレームレート・向き・色をそのまま使う。
/// ステッカーは元の動画の解像度に合わせて描いた透明な画像で、1コマずつ元のコマの上に重ねるだけにし、動画そのものを縮めたり切り抜いたりはしない。
/// 書き出しはHEVCのいちばん高い画質(非対応ならH.264のいちばん高い画質)。音声はそのまま残す(書き出しは元の動画のトラックをすべて使う)。
/// 上限(1.8.1 (6)から2分。それまでは30秒)より長い動画は、選んだ部分(`ShareVideoClip.timeRange`)だけを書き出す
/// (1.8.0 (14)の追加の声。別の画面で再圧縮はしない)。
///
/// 書き出しは`AVAssetExportSession`が元の動画を少しずつ読んで書くので、2分の4K動画でも動画全体をメモリに載せない
/// (シミュレータでの計測は`ShareVideoExportPerformanceTests`)。長い書き出しの間に画面が消えるとアプリが裏に回って書き出しが
/// 止まるので、書き出し中は自動ロックを止める(`ShareVideoExportIdleTimer`)。
///
/// 重ね方は、はじめ`AVVideoCompositionCoreAnimationTool`(CALayer)にしたが、シミュレータでの書き出しがCore Animationの描画の中で
/// 落ちた(IOSurfaceの作成でXPCの誤用として止まる)。Core Imageで重ねる`AVVideoComposition(applyingFiltersTo:)`(iOS 26)に替えた。
/// こちらは元の動画の向き(`preferredTransform`)を当てたコマを渡してくれ、解像度(`renderSize`)とフレームレート(`frameDuration`)も
/// 元の動画から決まる。HDRの動画を編集するときにAppleが勧める方法でもあり、HDRの色のまま重ねられる(実機のHDR動画では未確認)。
nonisolated enum ShareVideoExporter {
    enum ExportError: Error {
        case noVideoTrack
        case cannotCreateSession
    }

    /// 書き出せなかったときにユーザーに見せる文。2分の動画を4つ書き出すと数GBになるので、空き容量が足りないときはそう伝える。
    static func failureMessage(for error: Error, fallback: String) -> String {
        isOutOfSpace(error) ? "iPhoneの空き容量が足りず、書き出せませんでした" : fallback
    }

    /// 空き容量が足りずに書き出せなかったか。`AVAssetExportSession`は`AVError.diskFull`、ファイルの書き込みは
    /// `CocoaError.fileWriteOutOfSpace`で知らせる(下にある元のエラーもたどる)。
    static func isOutOfSpace(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == AVFoundationErrorDomain, nsError.code == AVError.Code.diskFull.rawValue { return true }
        if nsError.domain == NSCocoaErrorDomain, nsError.code == CocoaError.Code.fileWriteOutOfSpace.rawValue { return true }
        if nsError.domain == NSPOSIXErrorDomain, nsError.code == Int(ENOSPC) { return true }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? Error { return isOutOfSpace(underlying) }
        return false
    }

    /// `overlay`(透明な画像)を動画の真ん中に、縦横比を保って画面いっぱいに収めて重ね、`destination`(.mov)に書き出す。
    /// `progress`は書き出しの進み具合(0〜1)。キャンセルは呼び出し側のTaskを取り消す。
    static func export(
        source: URL, timeRange: CMTimeRange?, overlay: CGImage, to destination: URL,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws {
        let asset = AVURLAsset(url: source)
        guard try await !asset.loadTracks(withMediaType: .video).isEmpty else { throw ExportError.noVideoTrack }
        let sticker = CIImage(cgImage: overlay)
        let composition = try await AVVideoComposition(applyingFiltersTo: asset) { parameters in
            // Core Imageの座標は左下が原点。真ん中に置くので、上下の位置は画面の座標と同じになる。
            let source = parameters.sourceImage
            let frame = stickerFrame(imageSize: sticker.extent.size, in: parameters.renderSize)
            let placed = sticker
                .transformed(by: CGAffineTransform(scaleX: frame.width / sticker.extent.width, y: frame.height / sticker.extent.height))
                .transformed(by: CGAffineTransform(translationX: frame.minX, y: frame.minY))
            return AVCIImageFilteringResult(resultImage: placed.composited(over: source).cropped(to: source.extent))
        }

        let preset = await preset(for: asset)
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else { throw ExportError.cannotCreateSession }
        session.videoComposition = composition
        if let timeRange { session.timeRange = timeRange }
        session.shouldOptimizeForNetworkUse = true

        let states = session.states(updateInterval: 0.1)
        let progressTask = Task {
            for await state in states {
                if case .exporting(let exporting) = state { progress(exporting.fractionCompleted) }
            }
        }
        defer { progressTask.cancel() }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        // Taskを取り消すと書き出しも止まり、CancellationErrorが投げられる。
        try await session.export(to: destination, as: .mov)
        progress(1)
    }

    /// HEVCのいちばん高い画質。書き出せない(HEVC非対応の端末など)ときはH.264のいちばん高い画質。
    static func preset(for asset: AVAsset) async -> String {
        let isHEVCAvailable = await AVAssetExportSession.compatibility(
            ofExportPreset: AVAssetExportPresetHEVCHighestQuality, with: asset, outputFileType: .mov
        )
        return isHEVCAvailable ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
    }

    /// ステッカー(カードの大きさの透明な画像)を動画の画面に縦横比を保って収めた枠。真ん中に置く。
    /// プレビュー(`ShareCardInteractivePreview`)も同じ置き方にする。`renderSize`は元の動画の向きを当てた後の大きさ(px)。
    static func stickerFrame(imageSize: CGSize, in renderSize: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0 else { return .zero }
        let scale = min(renderSize.width / imageSize.width, renderSize.height / imageSize.height)
        let size = CGSize(width: imageSize.width * scale, height: imageSize.height * scale)
        return CGRect(x: (renderSize.width - size.width) / 2, y: (renderSize.height - size.height) / 2, width: size.width, height: size.height)
    }
}

/// シェアに選んだ動画(1.8.0 (14))。写真ライブラリから一時フォルダに写したファイルと、プレビュー・書き出しに要る大きさと長さ。
nonisolated struct ShareVideoClip: Equatable, Sendable {
    /// 使える長さの上限(秒)。長い動画は、使う部分の始まり(`startSeconds`)を選ぶ。
    /// 1.8.0 (14)では「対応動画は30秒までがいいかも」との声から30秒にし、1.8.1 (6)で「2分までにしたい」との声から2分にした。
    static let maximumSeconds: Double = 120
    /// 上限を画面に出す言い方(「使う2分」「2分まで」)。`maximumSeconds`を変えたらここも変える。
    static let maximumDurationText = "2分"

    let url: URL
    /// 向きを当てた後の大きさ(px)。縦に撮った動画は縦長になる。
    let displaySize: CGSize
    let durationSeconds: Double
    /// 使う部分の始まり(秒)。上限以下の動画では0のまま。
    var startSeconds: Double = 0

    /// 上限より長く、使う部分を選ぶ動画か。
    var needsTrimming: Bool { durationSeconds > Self.maximumSeconds }

    /// 始まりに選べるいちばん後ろ。
    var latestStartSeconds: Double { max(durationSeconds - Self.maximumSeconds, 0) }

    /// 書き出す範囲。上限以下ならnil(全部)。
    var timeRange: CMTimeRange? {
        guard needsTrimming else { return nil }
        let start = min(max(startSeconds, 0), latestStartSeconds)
        return CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600), duration: CMTime(seconds: Self.maximumSeconds, preferredTimescale: 600)
        )
    }

    /// 動画の大きさと長さを読む。
    static func load(url: URL) async throws -> ShareVideoClip {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw ShareVideoExporter.ExportError.noVideoTrack }
        let (naturalSize, transform) = try await track.load(.naturalSize, .preferredTransform)
        let duration = try await asset.load(.duration)
        return ShareVideoClip(url: url, displaySize: displaySize(naturalSize: naturalSize, transform: transform), durationSeconds: duration.seconds)
    }

    /// 向き(`preferredTransform`)を当てた後の大きさ。
    static func displaySize(naturalSize: CGSize, transform: CGAffineTransform) -> CGSize {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(transform)
        return CGSize(width: abs(rect.width), height: abs(rect.height))
    }
}

/// 写真ライブラリの動画を受け取るための型。受け取ったファイルはすぐ消されるので、一時フォルダ(`ShareVideoStorage`)に写す。
nonisolated struct ShareVideoFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { file in
            SentTransferredFile(file.url)
        } importing: { received in
            let destination = ShareVideoStorage.newFileURL(pathExtension: received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: destination)
            return ShareVideoFile(url: destination)
        }
    }
}

/// シェアの動画を置く一時フォルダ(選んだ動画の写しと、書き出した動画)。シェア画面を閉じたら消す。
nonisolated enum ShareVideoStorage {
    static var directory: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ShareVideo", isDirectory: true)
    }

    static func newFileURL(pathExtension: String) -> URL {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory.appendingPathComponent(UUID().uuidString).appendingPathExtension(pathExtension)
    }

    /// フォルダごと消す。消せなくても一時フォルダなのでOSがいずれ消す(シェアの邪魔はしない)。
    static func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }
}

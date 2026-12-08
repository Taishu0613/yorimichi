import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import SwiftUI
import Testing
@testable import WAGhack

/// 1.8.0 (14)の動画のステッカー。書き出した動画の解像度・フレームレート・向きが元と同じで、上限(1.8.1 (6)から2分)より長い動画は
/// 選んだ2分だけになるか。
/// 短いテスト動画をその場で作って確かめる。
@MainActor
struct ShareVideoExporterTests {
    @Test func 書き出しても解像度とフレームレートと向きは元のまま() async throws {
        // 横に撮って縦向きの印(90度回す)が付いた動画。表示は縦長(180×320)になる。
        let source = try await TestVideoMaker.make(
            naturalSize: CGSize(width: 320, height: 180), transform: CGAffineTransform(rotationAngle: .pi / 2).translatedBy(x: 0, y: -180),
            framesPerSecond: 24, seconds: 2
        )
        let clip = try await ShareVideoClip.load(url: source)
        #expect(clip.displaySize == CGSize(width: 180, height: 320))
        #expect(!clip.needsTrimming)
        #expect(clip.timeRange == nil)

        let output = try await export(clip)
        let properties = try await TestVideoMaker.properties(of: output)
        #expect(properties.displaySize == CGSize(width: 180, height: 320))
        #expect(abs(properties.framesPerSecond - 24) < 0.5)
        #expect(abs(properties.seconds - 2) < 0.1)
    }

    @Test func 二分より長い動画は選んだ二分だけを書き出す() async throws {
        #expect(ShareVideoClip.maximumSeconds == 120)
        let source = try await TestVideoMaker.make(naturalSize: CGSize(width: 160, height: 284), framesPerSecond: 10, seconds: 125)
        var clip = try await ShareVideoClip.load(url: source)
        #expect(clip.needsTrimming)
        #expect(abs(clip.latestStartSeconds - 5) < 0.1)
        clip.startSeconds = 4
        #expect(clip.timeRange?.start.seconds == 4)
        // 始まりは後ろに出し過ぎない。
        var late = clip
        late.startSeconds = 1000
        #expect(abs((late.timeRange?.start.seconds ?? 0) - 5) < 0.1)

        let output = try await export(clip)
        let properties = try await TestVideoMaker.properties(of: output)
        #expect(abs(properties.seconds - 120) < 0.2)
        #expect(properties.displaySize == CGSize(width: 160, height: 284))
        #expect(abs(properties.framesPerSecond - 10) < 0.5)
    }

    @Test func 二分以下の動画は切らずに全部を書き出す() async throws {
        let source = try await TestVideoMaker.make(naturalSize: CGSize(width: 160, height: 284), framesPerSecond: 10, seconds: 90)
        let clip = try await ShareVideoClip.load(url: source)
        #expect(!clip.needsTrimming)
        #expect(clip.timeRange == nil)
    }

    /// 1.8.1 (6): 2分の動画を4つ書き出すと数GBになるので、空き容量が足りないときはそう伝える。
    @Test func 空き容量が足りないときはそう伝える() {
        let diskFull = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.diskFull.rawValue)
        #expect(ShareVideoExporter.failureMessage(for: diskFull, fallback: "書き出せませんでした").contains("空き容量"))
        let wrapped = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC)),
        ])
        #expect(ShareVideoExporter.isOutOfSpace(wrapped))
        let other = NSError(domain: AVFoundationErrorDomain, code: AVError.Code.unknown.rawValue)
        #expect(ShareVideoExporter.failureMessage(for: other, fallback: "書き出せませんでした") == "書き出せませんでした")
    }

    /// 1.8.0 (19): アプリに戻ったとき(`active`)だけ、動画があって一時停止にしていなければ流し直す。
    @Test func アプリに戻ったら一時停止にしていなければ動画を流し直す() {
        #expect(ShareVideoPlayback.shouldResume(after: .active, hasVideo: true, isPausedByUser: false))
        #expect(!ShareVideoPlayback.shouldResume(after: .active, hasVideo: true, isPausedByUser: true))
        #expect(!ShareVideoPlayback.shouldResume(after: .active, hasVideo: false, isPausedByUser: false))
        #expect(!ShareVideoPlayback.shouldResume(after: .inactive, hasVideo: true, isPausedByUser: false))
        #expect(!ShareVideoPlayback.shouldResume(after: .background, hasVideo: true, isPausedByUser: false))
        // 動画が無いうちに一時停止にしても、覚えておくだけ。外したら戻す。
        let playback = ShareVideoPlayback()
        playback.setPaused(true)
        #expect(playback.isPausedByUser)
        playback.stop()
        #expect(!playback.isPausedByUser)
    }

    @Test func ステッカーは動画の画面に縦横比を保って真ん中に収める() {
        let frame = ShareVideoExporter.stickerFrame(imageSize: CGSize(width: 1080, height: 1920), in: CGSize(width: 1920, height: 1080))
        #expect(abs(frame.height - 1080) < 0.01)
        #expect(abs(frame.midX - 960) < 0.01)
        let same = ShareVideoExporter.stickerFrame(imageSize: CGSize(width: 1080, height: 1920), in: CGSize(width: 2160, height: 3840))
        #expect(same == CGRect(x: 0, y: 0, width: 2160, height: 3840))
    }

    private func export(_ clip: ShareVideoClip) async throws -> URL {
        let card = ShareCardSubject.trivia(
            TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", topic: .highlights("城がある。")),
            map: nil, highlightedCodes: []
        )
        let model = ShareCardModel(subject: card, size: .story, isVideoSticker: true, arrangement: .lineMap)
        let sticker = try #require(ShareCardRenderer.renderSticker(model, videoSize: clip.displaySize))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        try await ShareVideoExporter.export(source: clip.url, timeRange: clip.timeRange, overlay: sticker, to: output)
        return output
    }
}

/// テスト・見本用の短い動画を作る。
enum TestVideoMaker {
    struct Properties {
        let displaySize: CGSize
        let framesPerSecond: Float
        let seconds: Double
    }

    /// `draw`で1コマずつ描いた、音声の無い動画(既定はH.264)。描き方を渡さなければ、コマごとに色の変わる地。
    static func make(
        naturalSize: CGSize, transform: CGAffineTransform = .identity, framesPerSecond: Int32, seconds: Int,
        codec: AVVideoCodecType = .h264, draw: ((Int, CGContext, CGSize) -> Void)? = nil
    ) async throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: codec,
            AVVideoWidthKey: Int(naturalSize.width),
            AVVideoHeightKey: Int(naturalSize.height),
        ])
        input.transform = transform
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Int(naturalSize.width),
            kCVPixelBufferHeightKey as String: Int(naturalSize.height),
        ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let frameCount = Int(framesPerSecond) * seconds
        for index in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            let buffer = try #require(pixelBuffer(size: naturalSize, pool: adaptor.pixelBufferPool) { context in
                if let draw {
                    draw(index, context, naturalSize)
                } else {
                    let hue = CGFloat(index % 60) / 60
                    context.setFillColor(CGColor(red: hue, green: 0.5, blue: 1 - hue, alpha: 1))
                    context.fill(CGRect(origin: .zero, size: naturalSize))
                }
            })
            #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: framesPerSecond)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    static func properties(of url: URL) async throws -> Properties {
        let asset = AVURLAsset(url: url)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let (naturalSize, transform, framesPerSecond) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        let duration = try await asset.load(.duration)
        return Properties(
            displaySize: ShareVideoClip.displaySize(naturalSize: naturalSize, transform: transform),
            framesPerSecond: framesPerSecond, seconds: duration.seconds
        )
    }

    private static func pixelBuffer(size: CGSize, pool: CVPixelBufferPool?, draw: (CGContext) -> Void) -> CVPixelBuffer? {
        var buffer: CVPixelBuffer?
        if let pool {
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
        } else {
            CVPixelBufferCreate(nil, Int(size.width), Int(size.height), kCVPixelFormatType_32BGRA, nil, &buffer)
        }
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        draw(context)
        return buffer
    }
}

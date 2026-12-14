import AVFoundation
import CoreGraphics
import Foundation
import Testing
@testable import WAGhack

/// 2分の動画の書き出しの時間とメモリを測る(1.8.1 (6)、動画の上限を30秒から2分にしたとき)。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_VIDEO_PERF_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareVideoExportPerformanceTests ...`
/// `SHARE_VIDEO_PERF_CASES`(既定は`3840x2160@30,1920x1080@30`)の大きさ・フレームレートで2分(`SHARE_VIDEO_PERF_SECONDS`で変えられる)の
/// HEVCの動画を作り(作ったものはフォルダに残して次から使う)、ステッカーを重ねて書き出す。
/// シミュレータのHEVCの書き出しはとても遅い(1080pの2分で約17分)ので、4Kは短くして、メモリが長さで増えないかを`footprintTimeline`で見る。書き出しにかかった時間・メモリ(phys_footprint)の最大と書き出し前・
/// メインスレッドが止まったいちばん長い時間・書き出したファイルの大きさを、標準出力と`perf.json`に書く。
/// 動画の中身は細かい模様を動かしたもので、本物の映像と同じ重さではない(シミュレータはMacで動くので、実機の時間の目安にもならない)。
@MainActor
struct ShareVideoExportPerformanceTests {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_VIDEO_PERF_DIR"]
    private static let durationSeconds = Int(ProcessInfo.processInfo.environment["SHARE_VIDEO_PERF_SECONDS"] ?? "") ?? 120

    struct Result: Encodable {
        let name: String
        let sourceMegabytes: Double
        let exportSeconds: Double
        let baselineFootprintMegabytes: Double
        let peakFootprintMegabytes: Double
        let longestMainThreadGapMilliseconds: Double
        let outputMegabytes: Double
        let outputSeconds: Double
        let outputWidth: Double
        let outputHeight: Double
        let outputFramesPerSecond: Float
        /// 書き出しの始めから(秒)と、そのときのメモリ(MB)。長さに比べて増えていかないかを見る。
        let footprintTimeline: [[Double]]
    }

    @Test(.enabled(if: outputDirectory != nil)) func 二分の動画を書き出す時間とメモリ() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let cases = (ProcessInfo.processInfo.environment["SHARE_VIDEO_PERF_CASES"] ?? "3840x2160@30,1920x1080@30")
            .split(separator: ",").map(String.init)
        var results: [Result] = []
        for spec in cases {
            let (size, framesPerSecond) = try #require(Self.parse(spec))
            let source = try await Self.source(size: size, framesPerSecond: framesPerSecond, in: directory)
            results.append(try await Self.measure(name: spec, source: source))
            let last = results[results.count - 1]
            print("""
            [ShareVideoExportPerf] \(spec): 書き出し \(String(format: "%.1f", last.exportSeconds))秒, \
            メモリ \(Int(last.baselineFootprintMegabytes))→最大\(Int(last.peakFootprintMegabytes))MB, \
            メインスレッドの最長の停止 \(Int(last.longestMainThreadGapMilliseconds))ms, \
            出力 \(Int(last.outputMegabytes))MB / \(String(format: "%.1f", last.outputSeconds))秒 / \
            \(Int(last.outputWidth))x\(Int(last.outputHeight)) @\(last.outputFramesPerSecond)
            """)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(results).write(to: directory.appendingPathComponent("perf.json"))
    }

    private static func measure(name: String, source: URL) async throws -> Result {
        let clip = try await ShareVideoClip.load(url: source)
        #expect(!clip.needsTrimming)
        let card = ShareCardSubject.trivia(
            TriviaShareCardContent(municipalityName: "名古屋市", prefectureName: "愛知県", topic: .highlights("城がある。")),
            map: nil, highlightedCodes: []
        )
        let model = ShareCardModel(subject: card, size: .story, isVideoSticker: true, arrangement: .lineMap)
        let sticker = try #require(ShareCardRenderer.renderSticker(model, videoSize: clip.displaySize))
        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        defer { try? FileManager.default.removeItem(at: output) }

        let baseline = physicalFootprintMegabytes()
        let sampler = Sampler()
        // メモリを測る(裏のスレッド)と、メインスレッドが止まっていないかを見る(メインアクターで10msごとに起きる)。
        let started = ContinuousClock.now
        let memoryTask = Task.detached {
            while !Task.isCancelled {
                sampler.record(footprint: physicalFootprintMegabytes(), at: seconds(ContinuousClock.now - started))
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        let mainTask = Task { @MainActor in
            var last = ContinuousClock.now
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(10))
                let now = ContinuousClock.now
                sampler.record(mainGap: now - last)
                last = now
            }
        }
        try await ShareVideoExporter.export(source: clip.url, timeRange: clip.timeRange, overlay: sticker, to: output)
        let elapsed = ContinuousClock.now - started
        memoryTask.cancel()
        mainTask.cancel()

        let properties = try await TestVideoMaker.properties(of: output)
        #expect(abs(properties.seconds - Double(durationSeconds)) < 0.2)
        #expect(properties.displaySize == clip.displaySize)
        return Result(
            name: name,
            sourceMegabytes: fileMegabytes(source),
            exportSeconds: seconds(elapsed),
            baselineFootprintMegabytes: baseline,
            peakFootprintMegabytes: sampler.peakFootprint,
            longestMainThreadGapMilliseconds: seconds(sampler.longestMainGap) * 1000,
            outputMegabytes: fileMegabytes(output),
            outputSeconds: properties.seconds,
            outputWidth: properties.displaySize.width,
            outputHeight: properties.displaySize.height,
            outputFramesPerSecond: properties.framesPerSecond,
            footprintTimeline: sampler.timeline
        )
    }

    /// 2分(`durationSeconds`)のHEVCの動画。作ったものはフォルダに残し、次からはそれを使う(4Kは作るのに数分かかる)。
    private static func source(size: CGSize, framesPerSecond: Int32, in directory: URL) async throws -> URL {
        let url = directory.appendingPathComponent("source-\(Int(size.width))x\(Int(size.height))@\(framesPerSecond)-\(durationSeconds)s.mov")
        if FileManager.default.fileExists(atPath: url.path) { return url }
        let made = try await TestVideoMaker.make(
            naturalSize: size, framesPerSecond: framesPerSecond, seconds: durationSeconds, codec: .hevc
        ) { index, context, size in
            drawPattern(index: index, context: context, size: size)
        }
        try FileManager.default.moveItem(at: made, to: url)
        return url
    }

    /// 色の変わる地に、細かい四角の模様を少しずつ動かして描く(真っ平らな地だと圧縮が軽すぎるため)。
    private static func drawPattern(index: Int, context: CGContext, size: CGSize) {
        let hue = CGFloat(index % 240) / 240
        context.setFillColor(CGColor(red: hue, green: 0.4, blue: 1 - hue, alpha: 1))
        context.fill(CGRect(origin: .zero, size: size))
        let cell = size.width / 48
        let offset = CGFloat(index % 48) * cell / 8
        var row = 0
        var y: CGFloat = 0
        while y < size.height {
            var column = 0
            var x: CGFloat = -cell + offset
            while x < size.width {
                let seed = (row * 31 + column * 17 + index / 4) % 7
                context.setFillColor(CGColor(gray: CGFloat(seed) / 7, alpha: 0.6))
                context.fill(CGRect(x: x, y: y, width: cell * 0.8, height: cell * 0.8))
                x += cell
                column += 1
            }
            y += cell
            row += 1
        }
    }

    private static func parse(_ spec: String) -> (CGSize, Int32)? {
        let parts = spec.split(separator: "@")
        guard parts.count == 2, let framesPerSecond = Int32(parts[1]) else { return nil }
        let dimensions = parts[0].split(separator: "x").compactMap { Double($0) }
        guard dimensions.count == 2 else { return nil }
        return (CGSize(width: dimensions[0], height: dimensions[1]), framesPerSecond)
    }

    private static func fileMegabytes(_ url: URL) -> Double {
        let bytes = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.doubleValue ?? 0
        return bytes / 1_048_576
    }

    nonisolated private static func seconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
    }

    nonisolated private static func physicalFootprintMegabytes() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    /// 測った値の最大を持つ。メモリは裏のスレッド、メインスレッドの停止はメインアクターから書くので、鍵をかける。
    nonisolated final class Sampler: @unchecked Sendable {
        private let lock = NSLock()
        private var footprint: Double = 0
        private var mainGap: Duration = .zero
        private var samples: [[Double]] = []
        private var lastSampleSecond = -1

        var peakFootprint: Double { lock.withLock { footprint } }
        var longestMainGap: Duration { lock.withLock { mainGap } }
        var timeline: [[Double]] { lock.withLock { samples } }

        /// 最大を覚え、1秒ごとに1つ(`timeline`)残す。
        func record(footprint value: Double, at second: Double) {
            lock.withLock {
                footprint = max(footprint, value)
                if Int(second) > lastSampleSecond {
                    lastSampleSecond = Int(second)
                    samples.append([second.rounded(), value.rounded()])
                }
            }
        }

        func record(mainGap value: Duration) {
            lock.withLock { mainGap = max(mainGap, value) }
        }
    }
}

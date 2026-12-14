import Foundation
import Observation
import QuartzCore
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// シェアの画像編集の重さを測る(1.8.1 (3)、iPhone 13で「ポリゴンを動かす・選択肢を変えると固まる」との報告から)。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_PERF_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCardEditorPerformanceTests ...`
/// 既定の選択(写真・ポリゴン「大きく」・県の中の位置・市区町村の線オフ)のカードを窓に載せ、指で動かしたのと同じく
/// 位置を1コマずつ変えてメインスレッドの時間を測る。結果は標準出力と`perf.json`に書く。
/// `SHARE_CARD_PERF_RECORD_SECONDS`を渡すと、その秒数だけ窓に出したままポリゴンを左右に動かし続ける(画面の録画用)。
@MainActor
struct ShareCardEditorPerformanceTests {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_PERF_DIR"]

    @Observable
    final class Driver {
        var position: ShareCardPosition
        var isInteracting = false

        init(position: ShareCardPosition) {
            self.position = position
        }
    }

    private struct Harness: View {
        let model: ShareCardModel
        @Bindable var driver: Driver

        var body: some View {
            ShareCardInteractivePreview(
                model: model, rendered: nil, size: model.size, position: $driver.position, isInteracting: $driver.isInteracting,
                initialPosition: .initial(for: model.arrangement)
            )
            .padding(16)
        }
    }

    private struct Timing: Codable {
        let name: String
        let averageMilliseconds: Double
        let maximumMilliseconds: Double
        let count: Int
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 編集の重さを測る() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = SilhouetteMapStore()
        var timings: [Timing] = []

        let towns = [
            ShareMunicipalityTarget(code: "13113", name: "渋谷区", prefectureName: "東京都"),
            ShareMunicipalityTarget(code: "01204", name: "旭川市", prefectureName: "北海道"),
        ]
        for town in towns {
            let model = try await Self.firstVisitModel(town, store: store)
            let shape = try #require(model.locationShape)
            let map = try #require(shape.map)

            // 外形をまとめる形(`MergedSilhouetteShape`)を1回作る時間。
            let rect = CGRect(x: 0, y: 0, width: 330, height: 420)
            timings.append(Self.measure("\(town.name) 外形の形を作る", count: 5) {
                _ = MergedSilhouetteShape(rings: map.areas.flatMap(\.rings), aspectRatio: map.aspectRatio, seamWidth: 2.5).path(in: rect)
            })

            // 窓に載せて、ポリゴンを動かす・ピンチする・テキストを動かす。
            let driver = Driver(position: model.position)
            let (window, host) = try Self.show(Harness(model: model, driver: driver))
            host.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let start = driver.position
            timings.append(Self.measureFrames("\(town.name) ポリゴンを動かす", count: 60, host: host) { frame in
                driver.position.polygonOffset = CGSize(width: CGFloat(frame) * 2, height: CGFloat(frame))
            })
            driver.position = start
            timings.append(Self.measureFrames("\(town.name) テキストを動かす", count: 60, host: host) { frame in
                driver.position.offset = CGSize(width: 0, height: -CGFloat(frame) * 2)
            })
            driver.position = start
            timings.append(Self.measureFrames("\(town.name) ピンチ", count: 40, host: host) { frame in
                driver.position.polygonScale = 0.7 + CGFloat(frame) * 0.015
            })
            window.isHidden = true

            // 選択肢を変えたときの、共有する画像の書き出し(`ShareCardRenderer.render`、メインスレッド)。
            var styled = model
            timings.append(Self.measure("\(town.name) 画像の書き出し", count: 6) {
                styled.boxStyle = styled.boxStyle == .whiteLine ? .blackLine : .whiteLine
                _ = ShareCardRenderer.render(styled)
            })
        }

        // シェア画面の本体(`ShareCardSheet.body`)が1コマごとに作り直していた、ポリゴン内容の形。
        let shibuya = towns[0]
        timings.append(Self.measure("渋谷区 ポリゴン内容の形を作る", count: 20) {
            _ = shibuya.locationShape(for: .location, in: store)
        })

        let footprint = Self.physicalFootprintMegabytes()
        for timing in timings {
            print(String(format: "PERF %@: avg %.2f ms, max %.2f ms (n=%d)", timing.name, timing.averageMilliseconds, timing.maximumMilliseconds, timing.count))
        }
        print(String(format: "PERF memory footprint: %.1f MB", footprint))
        let report: [String: AnyCodable] = ["timings": .timings(timings), "footprintMB": .number(footprint)]
        try JSONEncoder().encode(report).write(to: directory.appendingPathComponent("perf.json"))

        // 録画用: 窓に出したまま、ポリゴンを左右に動かし続ける(60コマ/秒で位置を変える)。
        if let seconds = Double(ProcessInfo.processInfo.environment["SHARE_CARD_PERF_RECORD_SECONDS"] ?? "") {
            let model = try await Self.firstVisitModel(towns[0], store: store)
            let driver = Driver(position: model.position)
            let (window, _) = try Self.show(Harness(model: model, driver: driver))
            try await Task.sleep(for: .seconds(1))
            let began = Date()
            var frame = 0
            // 1コマの間隔(位置を変えてから次に変えるまで)。メインスレッドが止まると延びる。
            var intervals: [Double] = []
            var last = CACurrentMediaTime()
            while Date().timeIntervalSince(began) < seconds {
                let phase = CGFloat(frame) / 60 * .pi
                driver.position.polygonOffset = CGSize(width: sin(phase) * 90, height: cos(phase * 0.5) * 60)
                frame += 1
                try await Task.sleep(for: .milliseconds(16))
                let now = CACurrentMediaTime()
                intervals.append((now - last) * 1000)
                last = now
            }
            window.isHidden = true
            let hitches = intervals.filter { $0 > 50 }.count
            print(String(format: "PERF 録画中のコマ: %d回, 平均間隔 %.1f ms, 最長 %.1f ms, 50ms超 %d回", intervals.count, intervals.reduce(0, +) / Double(max(intervals.count, 1)), intervals.max() ?? 0, hitches))
        }
    }

    // MARK: - 用意

    /// 初訪問のカード(写真、標準、白の線、ポリゴン「大きく」、県の中の位置・市区町村の線オフ)。シェア画面の初めの選択と同じ。
    private static func firstVisitModel(_ town: ShareMunicipalityTarget, store: SilhouetteMapStore) async throws -> ShareCardModel {
        await town.loadMap(in: store)
        await town.loadLocationMap(for: .location, in: store)
        let map = try #require(town.map(in: store))
        let shape = try #require(town.locationShape(for: .location, in: store))
        let subject = ShareCardSubject.firstVisit(
            FirstVisitShareCardContent(
                municipalityName: town.name, prefectureName: town.prefectureName, progress: ExplorationCount(visited: 124, total: 1_918),
                firstVisitDate: nil, prefectureProgress: ExplorationCount(visited: 12, total: 62), infoLine: .defaultLine
            ),
            map: map, highlightedCodes: town.highlightedCodes(in: map)
        )
        return ShareCardModel(
            subject: subject, size: .story, photo: photo(), boxStyle: .whiteLine, arrangement: .standard, polygonStyle: .large,
            position: .initial(for: .standard), locationShape: shape
        )
    }

    /// 1080×1920pxの写真(読み込んだ写真と同じ大きさ、`ShareCardPhotoLoader`)。
    private static func photo() -> UIImage {
        let size = ShareCardSize.story.pixelSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let colors = [UIColor(red: 0.3, green: 0.5, blue: 0.82, alpha: 1), UIColor(red: 0.98, green: 0.76, blue: 0.52, alpha: 1)].map(\.cgColor)
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            context.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
        }
    }

    private static func show(_ view: some View) throws -> (UIWindow, UIHostingController<AnyView>) {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = scene.effectiveGeometry.coordinateSpace.bounds
        let host = UIHostingController(rootView: AnyView(view))
        window.rootViewController = host
        window.makeKeyAndVisible()
        return (window, host)
    }

    // MARK: - 測る

    private static func measure(_ name: String, count: Int, _ body: () -> Void) -> Timing {
        var durations: [Double] = []
        for _ in 0..<count {
            let start = CACurrentMediaTime()
            body()
            durations.append((CACurrentMediaTime() - start) * 1000)
        }
        return Timing(name: name, averageMilliseconds: durations.reduce(0, +) / Double(count), maximumMilliseconds: durations.max() ?? 0, count: count)
    }

    /// 1コマずつ`change`で位置を変え、SwiftUIの更新(レイアウトと描くものの組み立て、メインスレッド)を終えるまでの時間。
    private static func measureFrames(_ name: String, count: Int, host: UIHostingController<AnyView>, change: (Int) -> Void) -> Timing {
        measure(name, count: count) {
            nextFrame += 1
            change(nextFrame)
            host.view.setNeedsLayout()
            host.view.layoutIfNeeded()
            CATransaction.flush()
        }
    }

    private static var nextFrame = 0

    private static func physicalFootprintMegabytes() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }

    private enum AnyCodable: Encodable {
        case timings([Timing])
        case number(Double)

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .timings(let value): try container.encode(value)
            case .number(let value): try container.encode(value)
            }
        }
    }
}

/// まとめた外形(`MergedSilhouetteShape`)は1回だけ作り、どの大きさでも同じ形を同じ倍率で縮めて使う(1.8.1 (3))。
struct MergedSilhouetteShapeTests {
    /// 隣り合う2つの正方形(間に細い隙間)。
    private let rings: [[CGPoint]] = [
        [CGPoint(x: 0, y: 0), CGPoint(x: 0.49, y: 0), CGPoint(x: 0.49, y: 1), CGPoint(x: 0, y: 1), CGPoint(x: 0, y: 0)],
        [CGPoint(x: 0.51, y: 0), CGPoint(x: 1, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0.51, y: 1), CGPoint(x: 0.51, y: 0)],
    ]

    @Test func 大きさが変わっても同じ形を同じ倍率で縮めて描く() {
        let shape = MergedSilhouetteShape(rings: rings, aspectRatio: 2, seamWidth: 2.5)
        let large = shape.path(in: CGRect(x: 0, y: 0, width: 300, height: 150)).boundingRect
        let small = shape.path(in: CGRect(x: 10, y: 20, width: 150, height: 75)).boundingRect
        #expect(abs(small.width - large.width / 2) < 0.01)
        #expect(abs(small.height - large.height / 2) < 0.01)
        #expect(abs(small.minX - (10 + large.minX / 2)) < 0.01)
        #expect(abs(small.minY - (20 + large.minY / 2)) < 0.01)
    }

    @Test func 一度描いた形は用意済みになる() async {
        // 作った形はアプリ全体で使い回す(`MergedSilhouetteCache.shared`)ため、同じ形を前に作っていると初めから用意済みになる。
        // テストが同じプロセスで繰り返し流れても落ちないよう、ほかと重ならない継ぎ目の太さで毎回別の形にする。
        let seamWidth = 2.5 + CGFloat.random(in: 0.001..<1)
        let shape = MergedSilhouetteShape(rings: rings, aspectRatio: 3, seamWidth: seamWidth)
        #expect(!shape.isPrepared)
        await shape.prepare()
        #expect(shape.isPrepared)
        // 輪を作り直しても中身が同じなら同じ形を使う。
        #expect(MergedSilhouetteShape(rings: rings.map { $0 }, aspectRatio: 3, seamWidth: seamWidth).isPrepared)
    }
}

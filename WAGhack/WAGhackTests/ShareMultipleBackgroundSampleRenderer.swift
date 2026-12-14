import AVFoundation
import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// 1.8.0 (25)の見本。写真3つと短い動画1つを敷いたシェア画面(1ページ目・2ページ目)、まとめて書き出している間のボタン、
/// まとめて書き出したファイル。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CARD_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareMultipleBackgroundSampleRenderer ...`
/// 写真は架空のもの(空と海の色違い)、動画はこのテストで作る3秒の動画。
@MainActor
struct ShareMultipleBackgroundSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CARD_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 写真3つと動画1つのシェアの見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let photos = [
            Self.fakePhoto(sky: UIColor(red: 0.3, green: 0.5, blue: 0.82, alpha: 1), sea: UIColor(red: 0.12, green: 0.3, blue: 0.42, alpha: 1)),
            Self.fakePhoto(sky: UIColor(red: 0.95, green: 0.62, blue: 0.45, alpha: 1), sea: UIColor(red: 0.25, green: 0.18, blue: 0.3, alpha: 1)),
            Self.fakePhoto(sky: UIColor(red: 0.55, green: 0.78, blue: 0.6, alpha: 1), sea: UIColor(red: 0.2, green: 0.35, blue: 0.2, alpha: 1)),
        ]
        let clip = try await ShareVideoClip.load(url: try await Self.makeVideo())
        let poster = await ShareVideoPoster.make(for: clip)
        #expect(poster != nil)
        let media: [ShareBackgroundItem.Media] = photos.map { .photo($0) } + [.video(clip, poster: poster)]

        try await writeSheetSnapshots(media: media, in: directory)
        try await writeProgressSnapshot(in: directory)
        try await writeExportedFiles(photos: photos, clip: clip, in: directory)
    }

    /// シェア画面全体(縦に長い窓)。1ページ目を撮り、プレビューを横にめくって2ページ目を撮る。
    private func writeSheetSnapshots(media: [ShareBackgroundItem.Media], in directory: URL) async throws {
        let container = try ModelContainer(
            for: SavedPlace.self, Municipality.self, VisitedPrefecture.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let municipality = Municipality(
            code: "13113", prefectureName: "東京都", municipalityName: "渋谷区", prefectureKana: "", municipalityKana: "",
            isPrefecture: false, prefectureCode: "13", historyTrivia: "", famousThingsTrivia: ""
        )
        context.insert(municipality)
        context.insert(SavedPlace(address: "渋谷区", latitude: 35.66, longitude: 139.7, municipality: municipality))
        try context.save()

        let defaults: [String: Any] = [
            ShareCardArrangement.storageKey: ShareCardArrangement.standard.rawValue,
            ShareCardShapeMode.storageKey: ShareCardShapeMode.location.rawValue,
            ShareCardPolygonStyle.storageKey: ShareCardPolygonStyle.large.rawValue,
            ShareCardStacking.storageKey: ShareCardStacking.stacked.rawValue,
        ]
        for (key, value) in defaults { UserDefaults.standard.set(value, forKey: key) }
        defer {
            for key in defaults.keys { UserDefaults.standard.removeObject(forKey: key) }
        }
        let shibuya = ShareMunicipalityTarget(code: "13113", name: "渋谷区", prefectureName: "東京都")
        let townSubject = MunicipalityShareSubject(target: shibuya, isVisited: true, highlightsText: "", legendText: "", spots: [])
        // 1ページ目、2ページ目(めくった後)、4ページ目(動画)を、その写真・動画を見ている状態で開いて撮る。
        // テストからはプレビューを指でめくれないため(スクロールの位置を直接動かすと、SwiftUIの見ているページが変わらない)。
        for (page, name) in [(0, "multi-sheet-page1"), (1, "multi-sheet-page2"), (3, "multi-sheet-page4-video")] {
            let sheet = ShareCardSheet(
                entry: .town(townSubject, initialKind: .firstVisit), silhouetteStore: SilhouetteMapStore(), initialBackgrounds: media,
                initialPage: page
            )
            .modelContainer(container)
            let windowSize = CGSize(width: 402, height: 1_500)
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: windowSize)
            window.rootViewController = UIHostingController(rootView: sheet)
            window.isHidden = false
            try await Task.sleep(for: .seconds(4))
            try snapshot(window, size: windowSize).write(to: directory.appendingPathComponent("\(name).png"))
            window.isHidden = true
        }
    }

    /// まとめて書き出している間のボタン(2つ目を書き出し中)。`ImageRenderer`では進み具合の棒が描けないので、窓に載せて撮る。
    private func writeProgressSnapshot(in directory: URL) async throws {
        let view = ShareBatchExportButton(
            state: .exporting(index: 1, count: 4, fraction: 0.45), count: 4, isReady: true, onExport: {}, onCancel: {}
        )
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Pop.paper)
        let windowSize = CGSize(width: 402, height: 110)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: windowSize)
        window.rootViewController = UIHostingController(rootView: view)
        window.isHidden = false
        try await Task.sleep(for: .seconds(1))
        try snapshot(window, size: windowSize).write(to: directory.appendingPathComponent("multi-export-progress.png"))
        window.isHidden = true
    }

    /// まとめて書き出したファイル。写真ごとに位置を変え(1つずつ動かせることを見る)、動画は書き出した動画と、その1コマを画像でも残す。
    private func writeExportedFiles(photos: [UIImage], clip: ShareVideoClip, in directory: URL) async throws {
        let store = SilhouetteMapStore()
        let shibuya = ShareMunicipalityTarget(code: "13113", name: "渋谷区", prefectureName: "東京都")
        await shibuya.loadMap(in: store)
        await shibuya.loadLocationMap(for: .location, in: store)
        let map = try #require(shibuya.map(in: store))
        let subject = ShareCardSubject.firstVisit(
            FirstVisitShareCardContent(
                municipalityName: shibuya.name, prefectureName: shibuya.prefectureName, progress: ExplorationCount(visited: 124, total: 1_918),
                firstVisitDate: Date(), prefectureProgress: ExplorationCount(visited: 12, total: 62), infoLine: .defaultLine
            ),
            map: map, highlightedCodes: shibuya.highlightedCodes(in: map)
        )
        let base = ShareCardModel(
            subject: subject, size: .story, boxStyle: .whiteLine, arrangement: .standard, polygonStyle: .large,
            locationShape: shibuya.locationShape(for: .location, in: store)
        )
        let placements: [ShareCardPlacement] = [.bottom, .top, .center, .bottom]
        var pages: [ShareBatchExportPage] = []
        for (index, placement) in placements.enumerated() {
            var model = base
            model.position = ShareCardPosition.initial.placed(at: placement)
            if index < photos.count {
                model.photo = photos[index]
                pages.append(ShareBatchExportPage(model: model, clip: nil))
            } else {
                model.isVideoSticker = true
                pages.append(ShareBatchExportPage(model: model, clip: clip))
            }
        }
        var progressLog: [Int] = []
        let files = try await ShareBatchExporter.export(pages) { index, _ in
            if progressLog.last != index { progressLog.append(index) }
        }
        #expect(files.count == 4)
        #expect(progressLog == [0, 1, 2, 3])
        for (index, file) in files.enumerated() {
            switch file {
            case .image(let image):
                try #require(image.pngData()).write(to: directory.appendingPathComponent("multi-exported-\(index + 1).png"))
            case .video(let url):
                let destination = directory.appendingPathComponent("multi-exported-\(index + 1).mov")
                try? FileManager.default.removeItem(at: destination)
                try FileManager.default.copyItem(at: url, to: destination)
                let exported = try await ShareVideoClip.load(url: url)
                #expect(exported.displaySize == clip.displaySize)
                let frame = try #require(await ShareVideoPoster.make(for: ShareVideoClip(url: url, displaySize: exported.displaySize, durationSeconds: exported.durationSeconds)))
                try #require(frame.pngData()).write(to: directory.appendingPathComponent("multi-exported-\(index + 1)-frame.png"))
            }
        }
    }

    private func snapshot(_ window: UIWindow, size: CGSize) throws -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        return try #require(image.pngData())
    }

    /// 架空の写真。空と海の2色(色違いで3枚作り、めくったのが分かるようにする)。
    private static func fakePhoto(sky: UIColor, sea: UIColor) -> UIImage {
        let size = ShareCardSize.story.pixelSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [sky, UIColor(red: 0.98, green: 0.86, blue: 0.7, alpha: 1)].map(\.cgColor)
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.62), options: [.drawsAfterEndLocation])
            sea.setFill()
            cg.fill(CGRect(x: 0, y: size.height * 0.6, width: size.width, height: size.height * 0.4))
        }
    }

    /// 3秒の縦長の動画(1080×1920、30fps)。色が時間で変わる。
    private static func makeVideo() async throws -> URL {
        // シェア画面を閉じると`ShareVideoStorage`のフォルダごと消えるので、別の一時フォルダに作る(書き出しの見本にも使うため)。
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ShareSampleVideo", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension("mov")
        let size = CGSize(width: 1080, height: 1920)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.width, AVVideoHeightKey: size.height,
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: size.width, kCVPixelBufferHeightKey as String: size.height,
        ])
        writer.add(input)
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)
        let frameCount = 90
        for frame in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, try #require(adaptor.pixelBufferPool), &buffer)
            let pixelBuffer = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixelBuffer, [])
            let t = CGFloat(frame) / CGFloat(frameCount)
            let context = try #require(CGContext(
                data: CVPixelBufferGetBaseAddress(pixelBuffer), width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pixelBuffer), space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
            ))
            context.setFillColor(UIColor(hue: 0.55 + 0.3 * t, saturation: 0.55, brightness: 0.85, alpha: 1).cgColor)
            context.fill(CGRect(origin: .zero, size: size))
            context.setFillColor(UIColor(white: 1, alpha: 0.9).cgColor)
            context.fillEllipse(in: CGRect(x: 140 + 600 * t, y: 1_200, width: 200, height: 200))
            CVPixelBufferUnlockBaseAddress(pixelBuffer, [])
            adaptor.append(pixelBuffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }
}

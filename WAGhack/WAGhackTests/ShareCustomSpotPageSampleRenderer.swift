import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// 1.8.1 (5)の見本。写真3つを敷き、スポットの「カスタム」を写真ごとに書いたシェア画面。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_SHARE_CUSTOM_SPOT_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/ShareCustomSpotPageSampleRenderer ...`
/// 1. 1枚目に書いた / 2. 2枚目は1枚目を引き継ぐ / 3. 2枚目を書き換えた / 4. 1枚目を書き直した(2枚目は自分のまま、3枚目はついてくる)。
/// テストからは文字を打てないので、1枚目は保存に書き、2枚目の書き換えは開くときに渡す(`initialCustomSpots`)。写真は架空のもの。
@MainActor
struct ShareCustomSpotPageSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["SHARE_CUSTOM_SPOT_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func 写真ごとのカスタムの見本を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = try Self.makeContainer()
        let media: [ShareBackgroundItem.Media] = [
            .photo(Self.fakePhoto(sky: UIColor(red: 0.3, green: 0.5, blue: 0.82, alpha: 1))),
            .photo(Self.fakePhoto(sky: UIColor(red: 0.95, green: 0.62, blue: 0.45, alpha: 1))),
            .photo(Self.fakePhoto(sky: UIColor(red: 0.55, green: 0.78, blue: 0.6, alpha: 1))),
        ]
        let first = ShareCardCustomSpot(name: "大須の古着屋めぐり", detail: "レトロな古着を探して1日歩き回った")
        let rewrittenFirst = ShareCardCustomSpot(name: "名古屋城の金シャチ", detail: "天守の上で光る金シャチを見上げた")
        let second = ShareCardCustomSpotSetting(
            spot: ShareCardCustomSpot(name: "熱田神宮で朝の参拝", detail: "森の参道がひんやり気持ちよかった"), showsDetail: true
        )
        let shots: [(name: String, first: ShareCardCustomSpot, page: Int, overrides: [Int: ShareCardCustomSpotSetting])] = [
            ("1-page1-set", first, 0, [:]),
            ("2-page2-inheriting", first, 1, [:]),
            ("3-page2-edited", first, 1, [1: second]),
            ("4-page1-changed-page2-keeps", rewrittenFirst, 1, [1: second]),
            ("4-page1-changed-page3-follows", rewrittenFirst, 2, [1: second]),
        ]
        for shot in shots {
            try await writeSheet(
                media: media, first: shot.first, page: shot.page, overrides: shot.overrides, container: container,
                to: directory.appendingPathComponent("\(shot.name).png")
            )
        }
    }

    private func writeSheet(
        media: [ShareBackgroundItem.Media], first: ShareCardCustomSpot, page: Int, overrides: [Int: ShareCardCustomSpotSetting],
        container: ModelContainer, to url: URL
    ) async throws {
        let defaults: [String: Any] = [
            ShareCardArrangement.storageKey: ShareCardArrangement.standard.rawValue,
            ShareCardShapeMode.storageKey: ShareCardShapeMode.shapeOnly.rawValue,
            ShareCardPolygonStyle.storageKey: ShareCardPolygonStyle.large.rawValue,
            ShareCardCustomSpot.nameStorageKey: first.name,
            ShareCardCustomSpot.detailStorageKey: first.detail,
            ShareCardSpotChoice.showsDetailStorageKey: true,
        ]
        for (key, value) in defaults { UserDefaults.standard.set(value, forKey: key) }
        defer {
            for key in defaults.keys { UserDefaults.standard.removeObject(forKey: key) }
        }
        let nagoya = ShareMunicipalityTarget(code: "23106", name: "名古屋市中区", prefectureName: "愛知県")
        let townSubject = MunicipalityShareSubject(
            target: nagoya, isVisited: true, highlightsText: "", legendText: "",
            spots: [YorimichiSpot(rank: 1, name: "名古屋城", experience: .castle, action: nil, reason: nil)]
        )
        let sheet = ShareCardSheet(
            entry: .town(townSubject, initialKind: .spots), silhouetteStore: SilhouetteMapStore(), initialBackgrounds: media,
            initialPage: page, initialSpot: .custom, initialCustomSpots: overrides
        )
        .modelContainer(container)
        let windowSize = CGSize(width: 402, height: 1_900)
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: windowSize)
        window.rootViewController = UIHostingController(rootView: sheet)
        window.isHidden = false
        try await Task.sleep(for: .seconds(4))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: windowSize, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        window.isHidden = true
        try #require(image.pngData()).write(to: url)
    }

    private static func makeContainer() throws -> ModelContainer {
        let container = try ModelContainer(
            for: SavedPlace.self, Municipality.self, VisitedPrefecture.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let municipality = Municipality(
            code: "23101", prefectureName: "愛知県", municipalityName: "名古屋市千種区", prefectureKana: "", municipalityKana: "",
            isPrefecture: false, prefectureCode: "23", historyTrivia: "", famousThingsTrivia: ""
        )
        context.insert(municipality)
        context.insert(SavedPlace(address: "名古屋市千種区", latitude: 35.17, longitude: 136.95, municipality: municipality))
        try context.save()
        return container
    }

    /// 架空の写真。空の色違い(めくったのが分かるようにする)と海。
    private static func fakePhoto(sky: UIColor) -> UIImage {
        let size = ShareCardSize.story.pixelSize
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            let colors = [sky, UIColor(red: 0.98, green: 0.86, blue: 0.7, alpha: 1)].map(\.cgColor)
            let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 1])!
            cg.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height * 0.62), options: [.drawsAfterEndLocation])
            UIColor(red: 0.12, green: 0.3, blue: 0.42, alpha: 1).setFill()
            cg.fill(CGRect(x: 0, y: size.height * 0.6, width: size.width, height: size.height * 0.4))
        }
    }
}

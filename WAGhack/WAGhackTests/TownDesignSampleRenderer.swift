import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// ライブアクティビティの「よりみち」デザインと、市区町村詳細の見本。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_TOWN_DESIGN_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/TownDesignSampleRenderer ...`
/// 詳細の写真はアプリと同じWikipediaから取る。訪問記録は架空のもの。
@MainActor
struct TownDesignSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["TOWN_DESIGN_SAMPLE_DIR"]
    private static let windowSize = CGSize(width: 402, height: 874)

    private static let highlights = "鎌倉市は、鎌倉時代に約150年にわたって幕府が置かれた武士の都だ。"
    private static let legend = "鎌倉幕府が滅んだ日、870人余りが一つの寺で自ら命を絶った――。"

    @Test(.enabled(if: outputDirectory != nil))
    func ライブアクティビティの見本を書き出す() throws {
        typealias Place = TravelAttributes.ContentState
        func place(_ code: String, _ prefecture: String, _ town: String, recorded: Bool, legend: String? = Self.legend, night: Bool = false) -> Place {
            var guide = TravelAttributes.Guide(code: code, isRecorded: recorded, percentage: "12.1%", highlight: Self.highlights, legend: legend)
            guide.showsLegend = night
            return Place(prefectureCode: String(code.prefix(2)), prefecture: prefecture, municipality: town, updatedAt: .now, guide: guide)
        }
        let places = [
            place("14204", "神奈川県", "鎌倉市", recorded: true),
            place("14208", "神奈川県", "逗子市", recorded: false),
            place("26105", "京都府", "京都市東山区", recorded: false, night: true),
            // 県より大きく見える街、離島、長い名前、都市伝説のない街、測位前。
            place("22101", "静岡県", "静岡市葵区", recorded: false),
            place("13421", "東京都", "小笠原村", recorded: true),
            place("40134", "福岡県", "南さつま長い名前の町", recorded: true, legend: nil),
            Place(prefectureCode: "", prefecture: "", municipality: "", updatedAt: .now),
        ]
        for size in [DynamicTypeSize.large, .xxxLarge] {
            let sheet = VStack(spacing: 14) {
                ForEach(places.indices, id: \.self) { index in
                    TravelTownCard(place: places[index], tripID: "sample", isStale: index == 4)
                        .frame(width: 370)
                }
                ForEach(places.indices.prefix(3), id: \.self) { index in
                    TravelTownCard(place: places[index], tripID: "sample", isStale: false, inIsland: true)
                        .frame(width: 350)
                }
            }
            .padding(16)
            .background(Color(red: 0.42, green: 0.55, blue: 0.62))
            .dynamicTypeSize(size)
            let renderer = ImageRenderer(content: sheet)
            renderer.scale = 2
            try write(try #require(renderer.uiImage), name: size == .large ? "live-activity" : "live-activity-large-text")
        }
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 詳細画面の見本を書き出す() async throws {
        let container = try ModelContainer(
            for: SavedPlace.self, Municipality.self, VisitedPrefecture.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let store = SilhouetteMapStore()
        let spots = #"[{"name":"鶴岡八幡宮","category":"shrine","action":"武家の古都に参拝する","reason":"源頼朝ゆかりの、鎌倉の中心に建つ神社。"},{"name":"高徳院","category":"temple","action":"鎌倉大仏を見上げる","reason":"露座の大仏で知られる鎌倉を象徴する寺。"},{"name":"架空の名所","category":"town","action":"食べ歩きを楽しむ","reason":"写真のないスポットの見本。"}]"#
        let long = String(repeating: Self.highlights, count: 5)
        func town(_ code: String, _ prefecture: String, _ name: String, spots: String, legend: String) -> Municipality {
            let town = Municipality(code: code, prefectureName: prefecture, municipalityName: name, prefectureKana: "", municipalityKana: "",
                                    isPrefecture: false, prefectureCode: String(code.prefix(2)), historyTrivia: legend,
                                    famousThingsTrivia: long, spotsJSON: spots)
            container.mainContext.insert(town)
            return town
        }
        let kamakura = town("14204", "神奈川県", "鎌倉市", spots: spots, legend: String(repeating: Self.legend, count: 5))
        let zushi = town("14208", "神奈川県", "逗子市", spots: spots, legend: Self.legend)
        let empty = town("46219", "鹿児島県", "いちき串木野市", spots: "", legend: "")
        let visit = SavedPlace(address: "", latitude: 0, longitude: 0, municipality: kamakura)
        visit.firstVisitedAt = Date(timeIntervalSince1970: 1_793_633_400)
        visit.visitCount = 3
        container.mainContext.insert(visit)
        let old = SavedPlace(address: "", latitude: 0, longitude: 0, municipality: empty)
        container.mainContext.insert(old)
        try container.mainContext.save()

        for (name, town, legend, style) in [
            ("detail-visited", kamakura, false, UIUserInterfaceStyle.light),
            ("detail-legend", kamakura, true, .light),
            ("detail-unvisited", zushi, false, .light),
            ("detail-old-record-no-spots", empty, false, .light),
            ("detail-visited-dark", kamakura, false, .dark),
        ] {
            let screen = NavigationStack(path: .constant([0])) {
                Color.clear.navigationDestination(for: Int.self) { _ in
                    MunicipalityDetailScreen(municipality: town, fallbackName: town.municipalityName, opensLegend: legend)
                }
            }
            .environment(store)
            .modelContainer(container)
            let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
            let window = UIWindow(windowScene: scene)
            window.frame = CGRect(origin: .zero, size: Self.windowSize)
            window.rootViewController = UIHostingController(rootView: screen)
            window.windowLevel = .alert + 1
            window.overrideUserInterfaceStyle = style
            window.makeKeyAndVisible()
            // 代表写真とスポットの写真は1件ずつ届く。
            try await Task.sleep(for: .seconds(9))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(size: Self.windowSize, format: format).image { _ in
                window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            window.isHidden = true
            try write(image, name: name)
        }
    }

    private func write(_ image: UIImage, name: String) throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try #require(image.pngData()).write(to: directory.appendingPathComponent(name + ".png"))
    }
}

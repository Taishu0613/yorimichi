import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// 1.8.0 (32)の見本。東京都のページ(23区は「東京23区」の1行にまとまり、それ以外は「市町村」の見出しの下)と、
/// その行から進む東京23区の制覇率のページを書き出す。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_PREFECTURE_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/PrefectureExplorationSampleRenderer ...`
/// 訪問記録は架空のもの(23区の3区と多摩の2市)をメモリ上のデータベースに入れる。
@MainActor
struct PrefectureExplorationSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["PREFECTURE_SAMPLE_DIR"]
    private static let windowSize = CGSize(width: 402, height: 1_200)

    @Test(.enabled(if: outputDirectory != nil))
    func 東京都のページと東京23区のページを書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let container = try ModelContainer(
            for: SavedPlace.self, Municipality.self, VisitedPrefecture.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true)
        )
        let context = container.mainContext
        let wardNames = [
            "千代田区", "中央区", "港区", "新宿区", "文京区", "台東区", "墨田区", "江東区", "品川区", "目黒区", "大田区", "世田谷区",
            "渋谷区", "中野区", "杉並区", "豊島区", "北区", "荒川区", "板橋区", "練馬区", "足立区", "葛飾区", "江戸川区",
        ]
        var rows = wardNames.enumerated().map { index, name in ("13\(101 + index)", name) }
        rows += [("13201", "八王子市"), ("13202", "立川市"), ("13203", "武蔵野市"), ("13361", "大島町")]
        let visited: Set<String> = ["13101", "13113", "13123", "13201", "13203"]
        for (code, name) in rows {
            let municipality = Municipality(
                code: code, prefectureName: "東京都", municipalityName: name, prefectureKana: "", municipalityKana: "",
                isPrefecture: false, prefectureCode: "13", historyTrivia: "", famousThingsTrivia: "\(name)のひとこと"
            )
            context.insert(municipality)
            if visited.contains(code) {
                context.insert(SavedPlace(address: name, latitude: 35.68, longitude: 139.7, municipality: municipality))
            }
        }
        try context.save()

        try await render(
            NavigationStack { PrefectureExplorationScreen(prefectureCode: "13", name: "東京都") }.modelContainer(container),
            to: directory.appendingPathComponent("tokyo-page.png")
        )
        try await render(
            NavigationStack { TokyoSpecialWardsExplorationScreen() }.modelContainer(container),
            to: directory.appendingPathComponent("tokyo23-page.png")
        )
    }

    private func render(_ screen: some View, to url: URL) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: Self.windowSize)
        window.rootViewController = UIHostingController(rootView: screen)
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        try await Task.sleep(for: .seconds(1))
        try write(window, to: url)
        window.isHidden = true
    }

    private func write(_ window: UIWindow, to url: URL) throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: Self.windowSize, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(image.pngData()).write(to: url)
    }
}

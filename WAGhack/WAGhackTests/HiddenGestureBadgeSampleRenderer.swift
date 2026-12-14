import Foundation
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// 1.8.1 (2)の見本。「かくし技、みっけ！」の段ごとの獲得の知らせ・詳細・おもしろ機能で絞った図鑑と、
/// 「山手線の区、制覇」の知らせ・詳細を書き出す。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_HIDDEN_GESTURE_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/HiddenGestureBadgeSampleRenderer ...`
@MainActor
struct HiddenGestureBadgeSampleRenderer {
    private nonisolated static let outputDirectory = ProcessInfo.processInfo.environment["HIDDEN_GESTURE_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func かくし技みっけの段ごとの知らせと詳細と図鑑を書き出す() async throws {
        let directory = try makeDirectory()
        let (store, cleanup) = try makeStore()
        defer { cleanup() }

        // マスタが読み込まれた後の評価にするため、対象の市区町村を1つだけ持たせる(訪問は0件)。
        let summary = ExplorationSummary(prefectures: [], eligibleCodes: ["13101"])
        store.update(summary: summary)
        try await render(detail(.hiddenGesture, store), size: detailSize, to: directory.appendingPathComponent("hidden-detail-locked.png"))

        for (level, name) in [(1, "bronze"), (2, "silver"), (3, "gold")] {
            store.update(summary: summary, hiddenGestureLevel: level)
            let announcement = try #require(store.pendingAnnouncement)
            #expect(announcement == .newlyEarned([BadgeUnlock(id: .hiddenGesture, tierCount: level)]))
            try await render(banner(announcement, store), size: bannerSize, to: directory.appendingPathComponent("hidden-celebration-\(name).png"))
            store.markAnnounced(announcement)
            if level == 2 {
                try await render(detail(.hiddenGesture, store), size: detailSize, to: directory.appendingPathComponent("hidden-detail-silver.png"))
                try await render(
                    NavigationStack { BadgeCollectionView(initialCategory: .funFeatures) }.environment(store),
                    size: CGSize(width: 402, height: 1_500), to: directory.appendingPathComponent("collection-fun-features.png")
                )
            }
        }
        try await render(detail(.hiddenGesture, store), size: detailSize, to: directory.appendingPathComponent("hidden-detail-gold.png"))
    }

    @Test(.enabled(if: outputDirectory != nil))
    func 山手線の区制覇の知らせと詳細を書き出す() async throws {
        let directory = try makeDirectory()
        let (store, cleanup) = try makeStore()
        defer { cleanup() }

        let wards = zip(BadgeCatalog.tokyoSpecialWardCodes, wardNames).map { code, name in
            ExplorationMunicipality(code: code, name: name, prefectureCode: "13", prefectureName: "東京都", isPrefecture: false)
        }
        let calculator = ExplorationProgressCalculator()
        // 訪問の無い状態で一度評価し、はじめての評価のまとめを済ませておく。
        store.update(summary: calculator.summarize(municipalities: wards, visitedCodes: []))
        try await render(detail(.yamanoteWards, store), size: detailSize, to: directory.appendingPathComponent("yamanote-detail-locked.png"))

        // 知らせは、ほかのバッジ(はじめの足あと・東京23区の旅)と重ならない1枚の見た目を出すため、段ごとに直接作る。
        // 獲得の判定そのものは`BadgeTests`で確かめている。
        for (tierCount, name) in [(1, "bronze"), (2, "silver"), (3, "gold")] {
            let announcement = BadgeAnnouncement.newlyEarned([BadgeUnlock(id: .yamanoteWards, tierCount: tierCount)])
            try await render(banner(announcement, store), size: bannerSize, to: directory.appendingPathComponent("yamanote-celebration-\(name).png"))
        }
        // 渋谷区・新宿区・豊島区・千代田区・台東区の5区でシルバー。
        store.update(summary: calculator.summarize(municipalities: wards, visitedCodes: ["13113", "13104", "13116", "13101", "13106"]))
        try await render(detail(.yamanoteWards, store), size: detailSize, to: directory.appendingPathComponent("yamanote-detail-silver.png"))
    }

    private let bannerSize = CGSize(width: 402, height: 400)
    private let detailSize = CGSize(width: 402, height: 1_500)
    private let wardNames = [
        "千代田区", "中央区", "港区", "新宿区", "文京区", "台東区", "墨田区", "江東区", "品川区", "目黒区", "大田区", "世田谷区",
        "渋谷区", "中野区", "杉並区", "豊島区", "北区", "荒川区", "板橋区", "練馬区", "足立区", "葛飾区", "江戸川区",
    ]

    private func makeDirectory() throws -> URL {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makeStore() throws -> (BadgeStore, () -> Void) {
        let suiteName = "HiddenGestureBadgeSample-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        return (BadgeStore(userDefaults: userDefaults), { userDefaults.removePersistentDomain(forName: suiteName) })
    }

    private func detail(_ id: BadgeID, _ store: BadgeStore) -> some View {
        NavigationStack { BadgeDetailView(badgeID: id) }.environment(store)
    }

    private func banner(_ announcement: BadgeAnnouncement, _ store: BadgeStore) -> some View {
        ZStack(alignment: .bottom) {
            Color(red: 0.90, green: 0.94, blue: 0.90).ignoresSafeArea()
            BadgeUnlockBanner(
                announcement: announcement, statuses: store.statuses, showBadges: {}, dismiss: {}, share: { _ in }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
    }

    private func render(_ screen: some View, size: CGSize, to url: URL) async throws {
        let scene = try #require(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = UIHostingController(rootView: screen)
        window.overrideUserInterfaceStyle = .light
        window.makeKeyAndVisible()
        // 知らせのスタンプの演出が落ち着くまで待つ。
        try await Task.sleep(for: .seconds(2))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        try #require(image.pngData()).write(to: url)
        window.isHidden = true
    }
}

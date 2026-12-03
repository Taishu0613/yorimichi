import Foundation
import SwiftUI
import Testing
import UIKit
@testable import WAGhack

/// 1.8.1の見本。「かくし技、みっけ！」の獲得の知らせ・図鑑(未獲得)・詳細(未獲得と獲得済み)を書き出す。ふだんのテストでは動かさない。
///
/// `TEST_RUNNER_HIDDEN_GESTURE_SAMPLE_DIR=/path/to/dir xcodebuild test -only-testing:WAGhackTests/HiddenGestureBadgeSampleRenderer ...`
@MainActor
struct HiddenGestureBadgeSampleRenderer {
    private static let outputDirectory = ProcessInfo.processInfo.environment["HIDDEN_GESTURE_SAMPLE_DIR"]

    @Test(.enabled(if: outputDirectory != nil))
    func かくし技みっけの知らせと図鑑と詳細を書き出す() async throws {
        let directory = URL(fileURLWithPath: try #require(Self.outputDirectory))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let suiteName = "HiddenGestureBadgeSample-\(UUID().uuidString)"
        let userDefaults = try #require(UserDefaults(suiteName: suiteName))
        defer { userDefaults.removePersistentDomain(forName: suiteName) }

        // マスタが読み込まれた後の評価にするため、対象の市区町村を1つだけ持たせる(訪問は0件)。
        let summary = ExplorationSummary(prefectures: [], eligibleCodes: ["13101"])
        let store = BadgeStore(userDefaults: userDefaults)
        store.update(summary: summary)
        try await render(
            NavigationStack { BadgeCollectionView() }.environment(store),
            size: CGSize(width: 402, height: 2_000), to: directory.appendingPathComponent("collection-locked.png")
        )
        try await render(
            NavigationStack { BadgeDetailView(badgeID: .hiddenGesture) }.environment(store),
            size: CGSize(width: 402, height: 1_100), to: directory.appendingPathComponent("detail-locked.png")
        )

        // 長押しから詳細を1回開いた。
        store.update(summary: summary, longPressDetailOpenCount: 1)
        let announcement = try #require(store.pendingAnnouncement)
        #expect(announcement == .newlyEarned([BadgeUnlock(id: .hiddenGesture, tierCount: 1)]))
        let banner = ZStack(alignment: .bottom) {
            Color(red: 0.90, green: 0.94, blue: 0.90).ignoresSafeArea()
            BadgeUnlockBanner(
                announcement: announcement, statuses: store.statuses, showBadges: {}, dismiss: {}, share: { _ in }
            )
            .padding(.horizontal, 16)
            .padding(.bottom, 120)
        }
        try await render(banner, size: CGSize(width: 402, height: 500), to: directory.appendingPathComponent("celebration.png"))
        try await render(
            NavigationStack { BadgeDetailView(badgeID: .hiddenGesture) }.environment(store),
            size: CGSize(width: 402, height: 1_100), to: directory.appendingPathComponent("detail-earned.png")
        )
        try await render(
            NavigationStack { BadgeCollectionView() }.environment(store),
            size: CGSize(width: 402, height: 2_000), to: directory.appendingPathComponent("collection-earned.png")
        )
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

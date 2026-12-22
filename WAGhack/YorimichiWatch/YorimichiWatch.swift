import SwiftUI

@main
struct YorimichiWatch: App {
    @State private var model = WristSession()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            VStack(spacing: 3) {
                if model.notificationCode != nil {
                    Button("現在地に戻る") { model.current() }.font(.caption2)
                }
                if let town = model.town, model.status != .locked, model.status != .denied {
                    progress
                    WristDetail(town: town, live: model.live)
                } else {
                    switch model.status {
                    case .locked:
                        message("よりみち プレミアム", "iPhoneの「よりみち」の設定から購入・復元できます。", "applewatch")
                    case .offline:
                        message("iPhoneと未接続", "ペアリングしたiPhoneのよりみちを開いてください。", "iphone.slash")
                    case .denied:
                        message("位置情報が必要です", "設定でよりみちの位置情報を許可してください。", "location.slash")
                    case .uncertain:
                        message("街を特定できません", "境界付近では少し移動してからお試しください。", "map")
                    default:
                        ProgressView(model.status == .connecting ? "iPhoneに確認中" : "現在地を確認中")
                    }
                }
            }
            .onOpenURL { _ in model.current() }
        }
        .onChange(of: phase, initial: true) { _, next in model.scene(active: next == .active) }
    }

    /// 直近の街を見せたまま、確認の途中か失敗かを添える。
    @ViewBuilder
    private var progress: some View {
        switch model.status {
        case .connecting, .locating:
            Text("現在地を確認中").font(.caption2).foregroundStyle(.secondary)
        case .offline:
            Button("iPhoneと未接続・再確認") { model.refresh() }
                .buttonStyle(.plain).font(.caption2).foregroundStyle(.mint)
        case .uncertain:
            Button("現在地を特定できません・再確認") { model.refresh() }
                .buttonStyle(.plain).font(.caption2).foregroundStyle(.mint)
        default:
            EmptyView()
        }
    }

    private func message(_ title: String, _ hint: String, _ symbol: String) -> some View {
        ScrollView {
            VStack(spacing: 7) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.mint)
                Text(title).font(.headline)
                Text(hint).font(.caption2).foregroundStyle(.secondary)
                Button("再確認") { model.refresh() }.font(.caption)
            }.multilineTextAlignment(.center)
        }
    }
}

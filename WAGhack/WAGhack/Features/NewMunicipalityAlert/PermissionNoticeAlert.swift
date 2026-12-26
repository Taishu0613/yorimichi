import SwiftUI
import UIKit

/// 注意の文面を変えるための、設定を変えた機能。
enum PermissionNoticeFeature {
    case newMunicipalityAlert
    case autoRecord
}

extension View {
    /// 初訪問の通知・自動で記録の設定を変えた後に、足りない許可(位置情報が「常に」でない、など)を知らせ、設定アプリへ案内する。
    /// 脚注にも同じことを書いているが、読み飛ばされやすいため、変えたその場で一度だけ出す。
    /// Sectionに付けると中の行と脚注のそれぞれに付いて二重に出るため、1つの行か一覧そのものに付けること。
    func permissionNoticeAlert(
        _ notice: Binding<NewMunicipalityAlertMonitor.PermissionNotice?>, feature: PermissionNoticeFeature
    ) -> some View {
        modifier(PermissionNoticeAlertModifier(notice: notice, feature: feature))
    }
}

private struct PermissionNoticeAlertModifier: ViewModifier {
    @Binding var notice: NewMunicipalityAlertMonitor.PermissionNotice?
    let feature: PermissionNoticeFeature
    /// 閉じるアニメーションの間も題を出し続けるため、最後に出した注意を持つ。
    @State private var shownNotice: NewMunicipalityAlertMonitor.PermissionNotice?
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .onChange(of: notice) { _, notice in
                if let notice { shownNotice = notice }
            }
            .alert(
                (notice ?? shownNotice).map { Self.title(for: $0) } ?? "",
                isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } }),
                presenting: notice ?? shownNotice
            ) { _ in
                Button("設定アプリを開く") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                }
                Button("あとで", role: .cancel) {}
            } message: { notice in
                Text(Self.message(for: notice, feature: feature))
            }
    }

    static func title(for notice: NewMunicipalityAlertMonitor.PermissionNotice) -> String {
        switch notice {
        case .needsAlwaysLocation: "位置情報が「常に」になっていません"
        case .locationDenied: "位置情報が許可されていません"
        case .notificationsDenied: "通知が許可されていません"
        }
    }

    static func message(for notice: NewMunicipalityAlertMonitor.PermissionNotice, feature: PermissionNoticeFeature) -> String {
        let consequence = switch (notice, feature) {
        case (.needsAlwaysLocation, .newMunicipalityAlert): "このままでは、アプリを閉じている間は初訪問の通知が届きません。"
        case (.needsAlwaysLocation, .autoRecord): "このままでは、アプリを閉じている間は自動で記録できません。"
        case (.locationDenied, .newMunicipalityAlert), (.notificationsDenied, _): "このままでは、初訪問の通知が届きません。"
        case (.locationDenied, .autoRecord): "このままでは、自動で記録できません。"
        }
        let action = notice == .notificationsDenied
            ? "設定アプリで通知を許可してください。"
            : "設定アプリの「位置情報」で「常に」を選んでください。"
        return consequence + action
    }
}

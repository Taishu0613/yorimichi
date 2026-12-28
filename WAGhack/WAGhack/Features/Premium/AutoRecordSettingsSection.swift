import SwiftUI

/// 「設定」画面(SettingsScreen)の「よりみち プレミアム」。自動で記録とApple Watchの2つをまとめ、初訪問の通知の設定のすぐ下に置く。
/// 未購入なら機能ごとに購入画面への入口、購入済みならスイッチと使い方を出す。
///
/// 購入画面のシートは、このSectionではなく一覧(List)の側に`autoRecordPurchaseSheet`で付ける。
/// Sectionに付けたモディファイアは中の行と脚注のそれぞれに付くため、同じフラグのシートが2つになり、
/// 開いた直後に閉じてしまっていた。
struct AutoRecordSettingsSection: View {
    /// アプリのルートで渡される。プレビューなど渡されない場所では何も出さない。
    @Environment(NewMunicipalityAlertMonitor.self) private var monitor: NewMunicipalityAlertMonitor?
    @Environment(PremiumStore.self) private var premiumStore: PremiumStore?
    @Binding var isPurchasePresented: Bool
    @Binding var isWatchPurchasePresented: Bool
    @State private var permissionNotice: NewMunicipalityAlertMonitor.PermissionNotice?

    var body: some View {
        if let monitor, let premiumStore {
            Section {
                if premiumStore.isUnlocked {
                    Toggle(isOn: Binding(
                        get: { monitor.isAutoRecordEnabled },
                        set: { isOn in
                            let permissionCheck = monitor.setAutoRecordEnabled(isOn)
                            Task { permissionNotice = await permissionCheck?.value }
                        }
                    )) {
                        Label("自動で記録", systemImage: "checkmark.seal")
                    }
                    .tint(.teal)
                    .permissionNoticeAlert($permissionNotice, feature: .autoRecord)
                    // 通知と一緒に動く機能なので、通知がオフの間は操作できないようにする。
                    .disabled(!monitor.isEnabled)
                } else {
                    purchaseRow("自動で記録", systemImage: "checkmark.seal") { isPurchasePresented = true }
                }
                if premiumStore.isUnlocked {
                    Label("Apple Watchで街を確認", systemImage: "applewatch")
                    Text("Watchでよりみちを開くと、今いる街と記録状態が分かります。県の形をタップすると街の形に切り替わります。初訪問の通知はiPhoneの通知設定に従います。")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    purchaseRow("Apple Watchで街を確認", systemImage: "applewatch") { isWatchPurchasePresented = true }
                }
            } header: {
                PopSectionHeader(title: "よりみち プレミアム", marker: Pop.themeSoft)
            } footer: {
                Text(Self.footerText(isUnlocked: premiumStore.isUnlocked, isAlertEnabled: monitor.isEnabled))
            }
        }
    }

    private func purchaseRow(_ title: String, systemImage: String, action: @escaping () -> Void) -> some View {
        // .primaryなどはボタンの中ではテーマ色の濃淡になり、文字が薄くなる。
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                    .foregroundStyle(Color.primary)
                Spacer()
                Text("有料")
                    .foregroundStyle(Color.secondary)
                Image(systemName: "chevron.forward")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private static func footerText(isUnlocked: Bool, isAlertEnabled: Bool) -> String {
        if !isUnlocked {
            return "よりみち プレミアムに入ると、どちらも使えます。「自動で記録」は初訪問の通知と一緒にその場所を記録し、Apple Watchでは今いる街とみどころを手首で確認できます。"
        }
        if !isAlertEnabled {
            return "「自動で記録」は初訪問の通知をオンにすると使えます。"
        }
        return "アプリを閉じている間に初訪問の通知が届くとき、その場所も記録します。位置が大まかなときは記録せず、通知だけお知らせします。飛行機に乗っている間は通知も記録もしません。"
    }
}

extension View {
    /// `AutoRecordSettingsSection`の購入画面を出す。Sectionの外(一覧そのもの)に付けること。
    func autoRecordPurchaseSheet(isPresented: Binding<Bool>) -> some View {
        modifier(AutoRecordPurchaseSheetModifier(isPresented: isPresented))
    }
}

private struct AutoRecordPurchaseSheetModifier: ViewModifier {
    @Environment(NewMunicipalityAlertMonitor.self) private var monitor: NewMunicipalityAlertMonitor?
    @Environment(PremiumStore.self) private var premiumStore: PremiumStore?
    @Binding var isPresented: Bool
    /// 買ってオンにしたときの許可の確認。注意は購入画面を閉じてから出す(シートの上には重ねられないため)。
    @State private var permissionCheck: Task<NewMunicipalityAlertMonitor.PermissionNotice?, Never>?
    @State private var permissionNotice: NewMunicipalityAlertMonitor.PermissionNotice?

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $isPresented, onDismiss: {
                guard let check = permissionCheck else { return }
                permissionCheck = nil
                Task { permissionNotice = await check.value }
            }) {
                PremiumPurchaseScreen(onUnlocked: {
                    // 買ったのは使うためなので、そのままオンにする。通知がオフならスイッチだけ入り、通知をオンにすると動く。
                    permissionCheck = monitor?.setAutoRecordEnabled(true)
                })
                // 旅の記録のシートと同じく、ガラスが透けないよう白で塗る。
                .presentationBackground(Pop.paper)
            }
            .permissionNoticeAlert($permissionNotice, feature: .autoRecord)
            // サブスクリプションの期限切れや返金を、画面を開いたときに表示へ反映する。
            .task { await premiumStore?.refreshEntitlements() }
    }
}

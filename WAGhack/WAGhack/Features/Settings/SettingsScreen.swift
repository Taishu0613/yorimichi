import SwiftUI

/// 通知・有料機能・音量・地図の出典など、旅の記録そのものではない項目をまとめた画面。
/// 常駐シート(フッター)の右端の歯車ボタンから、シートで開く。
///
/// 以前はこれらを「旅の記録」の一覧の末尾に並べていたが、記録を見返す画面に設定が混ざって
/// 埋もれていたため、Apple Musicのタブバーの右端の検索ボタンのように、主役(旅の記録)と分けて置く。
/// 操作の部品(ピッカー・スイッチ)はiOS標準のままにし、見出しだけをほかの画面と同じ蛍光ペンの見出しにそろえる。
struct SettingsScreen: View {
    @Environment(\.dismiss) private var dismiss
    @State private var isAutoRecordPurchasePresented = false
    @State private var isWatchPurchasePresented = false

    @AppStorage("updates.lastReadVersion") private var lastReadVersion = ""
    @State private var isTutorialPresented = false

    var body: some View {
        NavigationStack {
            List {
                TravelModeSection()
                NewMunicipalityAlertSettingsSection()
                AutoRecordSettingsSection(isPurchasePresented: $isAutoRecordPurchasePresented,
                                          isWatchPurchasePresented: $isWatchPurchasePresented)
                SoundSettingsSection()
                VisitBackupSection()

                Section {
                    NavigationLink {
                        UpdateHistoryScreen()
                            .onAppear {
                                if AppUpdate.hasUnread(lastReadVersion: lastReadVersion) {
                                    lastReadVersion = AppUpdate.latest.version
                                }
                            }
                    } label: {
                        Label("アップデートのお知らせ", systemImage: "megaphone")
                    }
                    .badge(AppUpdate.hasUnread(lastReadVersion: lastReadVersion) ? Text("新着") : nil)
                    Button {
                        isTutorialPresented = true
                    } label: {
                        Label("使い方を見返す", systemImage: "book.closed")
                    }
                    Link(destination: ReviewRequestGate.ratingURL) {
                        Label("App Storeで評価する", systemImage: "star")
                    }
                } header: {
                    PopSectionHeader(title: "よりみちについて", marker: Pop.themeSoft)
                } footer: {
                    Text("星だけの評価でも大丈夫です。コメントは任意です。")
                }

                // マップの市区町村ポリゴンの出典(CC BY 4.0の表示義務)。地図の上は操作部品で埋まっているため、ここに置く。
                Section {
                    BoundaryAttributionView()
                } header: {
                    PopSectionHeader(title: "地図の境界データ", marker: Pop.themeSoft)
                }
            }
            .fullScreenCover(isPresented: $isTutorialPresented) {
                TutorialScreen(isReplay: true) { isTutorialPresented = false }
            }
            .autoRecordPurchaseSheet(isPresented: $isAutoRecordPurchasePresented)
            .sheet(isPresented: $isWatchPurchasePresented) {
                // Watchが目的の購入・復元で、訪問履歴の自動記録を有効にしない。
                PremiumPurchaseScreen(onUnlocked: {})
                    .presentationBackground(Pop.paper)
            }
            // 行のボタンや閉じるボタンの色を、地図のポリゴンと同じテーマ色にそろえる(既定の青にしない)。
            .tint(Pop.theme)
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(role: .close) {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview {
    SettingsScreen()
}

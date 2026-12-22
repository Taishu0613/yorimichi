import SwiftData
import SwiftUI

extension View {
    func confirmVisitDeletion(store: SavedPlacesStore, context: ModelContext) -> some View {
        // 閉じる時に選択が解除されても、削除するのは確認画面を開いた時の対象だけ。
        let places = store.pendingDeletion
        return alert(
            "「\(places.first?.displayName ?? "")」の記録を削除しますか？",
            isPresented: Binding(
                get: { !store.pendingDeletion.isEmpty },
                set: { if !$0 { store.cancelDeletion() } }
            )
        ) {
            Button("削除", role: .destructive) { store.delete(places, from: context) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text("この操作は取り消せません。")
        }
    }
}

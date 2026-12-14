import MapKit
import SwiftUI

/// 地図の上に浮かせる、現在地の「〇〇県〇〇市」ラベル。踏破率ヘッダーとは別の独立したピルとして置く。
/// タップで現在地の詳細シートを開く。
struct MapCurrentLocationBadge: View {
    let name: String
    /// 現在地の市区町村を記録済みか。見た目は変えず、読み上げだけで伝える。地図上では未記録の区域を
    /// 縁取りの脈打ち(`MapAreaEffectController`)で知らせているため、見えない人にも同じ情報を届ける。
    let isRecorded: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            Label {
                Text(name)
            } icon: {
                Image(systemName: "location.fill")
                    .foregroundStyle(Pop.theme)
            }
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                // 地図に浮かぶ操作はガラスにそろえる(ヘッダー・フッターと同じ)。アイコンだけテーマ色にする。
                .glassEffect(.regular, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("現在地：\(name)")
        .accessibilityValue(isRecorded ? "" : "未記録")
        .accessibilityHint("タップで現在地の詳細を表示します")
    }
}

/// 記録した場所のピンを表示するか・隠すかを切り替える丸ボタン。
/// 見た目は隣の「現在地へ戻る」ボタンと揃える(44pt・Liquid Glassの円)。
/// 選択肢が2つしかないのでメニューにはせず、1タップで切り替える。アイコンは今の状態を表す。
/// アイコンは目(表示中は`eye`、非表示中は`eye.slash`)。ピンの形(`mappin.and.ellipse`)はフッターの
/// 「ピンを立て直す」(記録)ボタンに使っていて、同じ絵だと記録のボタンと見分けが付かないため。
struct MapPinVisibilityButton: View {
    @Binding var showsPins: Bool

    var body: some View {
        Button("記録のピン", systemImage: showsPins ? "eye" : "eye.slash") {
            showsPins.toggle()
        }
        .labelStyle(.iconOnly)
        .font(.title2)
        .frame(width: 56, height: 56)
        .contentShape(Circle())
        .glassEffect(.regular, in: Circle())
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(showsPins ? "表示中" : "非表示")
        .sensoryFeedback(.selection, trigger: showsPins)
    }
}

/// 地図の見た目。塗った区域が主役になるよう、Apple標準の地図の強調を抑えた(`.muted`)薄い地図に固定する。
/// 施設は駅などの公共交通だけに絞り、地名と線路・駅がうっすら読める程度にする。
/// 以前は右下の丸ボタンで「道路」(標準の濃さ)と「線路」(この薄い地図)を切り替えていたが、
/// 薄い方をアプリの仕様として固定し、ボタンは無くした(1.8.1)。
enum MapAppearance {
    static let mapStyle: MapStyle = .standard(
        elevation: .realistic, emphasis: .muted, pointsOfInterest: .including([.publicTransport])
    )
}

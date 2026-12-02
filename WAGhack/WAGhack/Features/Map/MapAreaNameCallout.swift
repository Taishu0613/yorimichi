import SwiftUI

/// 地図を長押しした場所に出す、区域名の吹き出し。
/// 押している間は浮かせた区域と一緒に`MapLiftedAreaOverlay`が、指を離した後は`MapScreen`が長押しした座標に`Annotation`で置く。
///
/// 吹き出しの下端に小さな点を付け、指を置いた場所を指していると分かるようにする。
/// 訪れた区域にはチェックを添え、名前を見たついでに記録済みかも分かるようにする。
struct MapAreaNameCallout: View {
    /// 区域を浮かせている間に添える、上へスワイプすると詳細を開けることの案内。
    enum SwipeHint {
        /// まだ開くほど動かしていない。
        case swipeUp
        /// 指を離すと詳細が開く所まで動かした。
        case release

        var text: String {
            switch self {
            case .swipeUp: "上へスワイプで詳しく"
            case .release: "離すと開きます"
            }
        }
    }

    let name: String
    let isVisited: Bool
    /// nilなら名前だけを出す(指を離した後)。
    var swipeHint: SwipeHint?

    var body: some View {
        VStack(spacing: 4) {
            VStack(spacing: 2) {
                HStack(spacing: 4) {
                    if isVisited {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.teal)
                            .accessibilityLabel("記録済み")
                    }
                    Text(name)
                        .foregroundStyle(.primary)
                }
                .font(.subheadline.weight(.semibold))
                if let swipeHint {
                    Label(swipeHint.text, systemImage: "chevron.up")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(swipeHint == .release ? AnyShapeStyle(.teal) : AnyShapeStyle(.secondary))
                        .contentTransition(.opacity)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            // 再記録の吹き出し(`MapRerecordCallout`)・現在地バッジと同じガラスのピルにそろえる。
            .glassEffect(.regular, in: Capsule())
            Circle()
                .fill(.teal)
                .frame(width: 8, height: 8)
                .overlay { Circle().stroke(.background, lineWidth: 2) }
        }
        // 名前は眺めるだけのもの。続けて地図を操作できるよう、タッチは地図に通す。
        .allowsHitTesting(false)
    }
}

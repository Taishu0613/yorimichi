import SwiftUI

/// 白い字を載せても読める濃いティールと、夜色のカードで使う藤色。`Pop`の色より文字向きに調整してある。
enum TownPalette {
    static let teal = Color(red: 0.05, green: 0.51, blue: 0.59)
    static let lilac = Color(red: 0.73, green: 0.69, blue: 1)
}

/// 図鑑の写真の角に押すスタンプ。訪れた街は朱色の消印、まだの街は押す場所だけを点線で見せる。
struct TownVisitStamp: View {
    enum Mark: Equatable {
        /// 記録は最後に記録した日しか持たない。初訪問日と誤解されないよう、日付は入れない。
        case visited
        case waiting
    }

    let mark: Mark
    let silhouette: SilhouetteMap?

    static let size: CGFloat = 104
    private static let vermilion = Color(red: 0.77, green: 0.22, blue: 0.14)
    private static let paper = Color(red: 1, green: 0.98, blue: 0.93)

    private var ink: Color { mark == .waiting ? TownPalette.teal : Self.vermilion }

    var body: some View {
        ZStack {
            Circle().fill(mark == .waiting ? Color.white : Self.paper)
            if mark == .waiting {
                Circle().strokeBorder(ink, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            } else {
                Circle().strokeBorder(ink, lineWidth: 4)
                Circle().strokeBorder(ink, lineWidth: 1).padding(8)
            }
            VStack(spacing: 2) {
                if let silhouette {
                    shape(silhouette).frame(width: 40, height: 34)
                }
                switch mark {
                case .visited:
                    Text("訪問済み")
                case .waiting:
                    Text("これから")
                }
            }
            .font(.system(size: 11, weight: .black))
            .foregroundStyle(ink)
        }
        .frame(width: Self.size, height: Self.size)
        .rotationEffect(.degrees(mark == .waiting ? 0 : -9))
        .shadow(color: .black.opacity(0.14), radius: 4, y: 2)
        // 訪問の状態は見出しで読み上げる。
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func shape(_ map: SilhouetteMap) -> some View {
        let outline = SilhouetteShape(rings: map.areas.flatMap(\.rings), aspectRatio: map.aspectRatio, smoothsCorners: false)
        if mark == .waiting {
            outline.stroke(ink, style: StrokeStyle(lineWidth: 1.4, lineJoin: .round, dash: [3, 2.5]))
        } else {
            outline.fill(ink, style: FillStyle(eoFill: true))
        }
    }
}

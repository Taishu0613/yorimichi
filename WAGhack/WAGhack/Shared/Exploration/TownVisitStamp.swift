import SwiftUI

/// 図鑑の写真の角に押すスタンプ。訪れた街は朱色の消印、まだの街は押す場所だけを点線で見せる。
/// 色と二重の丸は、地図の目印や最近の記録の`VisitStamp`とそろえる。
struct TownVisitStamp: View {
    enum Mark: Equatable {
        /// 以前の版の記録は初訪問日を持たない。推測せず、日付のないスタンプにする。
        case visited(Date?)
        case waiting
    }

    let mark: Mark
    let silhouette: SilhouetteMap?

    static let size: CGFloat = 104
    private static let vermilion = Color(red: 0.77, green: 0.22, blue: 0.14)
    private static let paper = Color(red: 1, green: 0.98, blue: 0.93)

    private var ink: Color { mark == .waiting ? TravelPalette.teal : Self.vermilion }

    var body: some View {
        ZStack {
            Circle().fill(mark == .waiting ? Color.white.opacity(0.92) : Self.paper)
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
                case .visited(let date?):
                    Text("初訪問")
                    Text(Self.dateText(date)).monospacedDigit()
                case .visited(nil):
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
        // 日付と回数は見出しで読み上げる。
        .accessibilityHidden(true)
    }

    static func dateText(_ date: Date, calendar: Calendar = .current) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(day.year ?? 0).\(day.month ?? 0).\(day.day ?? 0)"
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

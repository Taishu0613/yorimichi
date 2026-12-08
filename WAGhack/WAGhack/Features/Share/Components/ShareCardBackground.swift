import SwiftUI
import UIKit

/// どのカードでも使う地・写真・アプリの印。

/// カードの地。薄いテーマ色に、水玉を散らしてPOPに見せる。
struct ShareCardBackground: View {
    var body: some View {
        Pop.themeSoft
            .overlay {
                Canvas { context, size in
                    let spacing: CGFloat = 22
                    var row = 0
                    var y: CGFloat = 0
                    while y < size.height + spacing {
                        var x: CGFloat = row.isMultiple(of: 2) ? 0 : spacing / 2
                        while x < size.width + spacing {
                            context.fill(Path(ellipseIn: CGRect(x: x - 1.5, y: y - 1.5, width: 3, height: 3)), with: .color(.white.opacity(0.8)))
                            x += spacing
                        }
                        y += spacing * 0.87
                        row += 1
                    }
                }
            }
    }
}

/// 右下に添えるアプリの印。
///
/// 写真の上では、箱と同じ見た目にする(1.8.0 (13))。
/// - アプリの色: 白い札(枠線ありなら細い枠も)にふだんの色の字。
/// - 白の線・黒の線: 箱と同じ色の字。枠線ありなら同じ色の細い線のカプセル、なしなら字とアイコンだけ(白は箱と同じ薄い影)。
/// - 書体は箱と同じ(明朝なら横に詰めた見出しの字)。アイコンは浮かないよう、字より少し小さくする。
struct ShareCardAppMark: View {
    let logoSize: CGFloat
    /// 写真の上に置くとき。
    var isOverPhoto = false
    /// 写真の上での見た目。写真が無いときは使わない。
    var boxStyle: ShareCardBoxStyle = .app
    @Environment(\.shareCardTypeface) private var typeface
    @Environment(\.shareCardBorder) private var border

    var body: some View {
        HStack(spacing: 8) {
            Spacer(minLength: 0)
            if isOverPhoto {
                photoMark
            } else {
                HStack(spacing: 8) {
                    icon(side: logoSize)
                    Text("よりみち")
                        .font(.system(size: logoSize * 0.55, weight: .black, design: .rounded))
                        .foregroundStyle(Pop.ink)
                }
            }
        }
    }

    /// 札(カプセル)を描くか。アプリの色はいつも白い札、線の版は枠線ありのときだけ線のカプセル。
    private var hasCapsule: Bool { boxStyle == .app || border == .shown }

    private var photoMark: some View {
        let textSize = logoSize * 0.55
        return HStack(spacing: logoSize * 0.25) {
            icon(side: logoSize * 0.78)
            Text("よりみち")
                .font(typeface == .gothic ? .system(size: textSize, weight: .black, design: .rounded) : typeface.heading(size: textSize * 1.1))
                .tracking(typeface.headingTracking(size: textSize))
                .foregroundStyle(boxStyle.primary())
        }
        .padding(.vertical, hasCapsule ? logoSize * 0.15 : 0)
        .padding(.leading, hasCapsule ? logoSize * 0.2 : 0)
        .padding(.trailing, hasCapsule ? logoSize * 0.4 : 0)
        .background {
            if boxStyle == .app {
                Capsule().fill(Color.white.opacity(0.88))
            }
        }
        .overlay {
            if border == .shown {
                Capsule().stroke(boxStyle == .app ? Pop.border : boxStyle.primary(), lineWidth: 1)
            }
        }
        .compositingGroup()
        .shadow(color: boxStyle == .whiteLine ? .black.opacity(0.45) : .clear, radius: 2.5, y: 1)
    }

    private func icon(side: CGFloat) -> some View {
        Image("LaunchLogo")
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
    }
}

/// 写真をカードいっぱいに敷く。初訪問・豆知識のカードで共通。
struct ShareCardPhotoBackground: View {
    let photo: UIImage
    let size: CGSize

    var body: some View {
        Image(uiImage: photo)
            .resizable()
            .scaledToFill()
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

/// 写真を敷いたカードで、形と箱を並べる範囲の余白(1.8.0 (10))。
/// 縦長はストーリーズの上下に重なるアプリの表示(上約60pt・下約83pt)に箱の文字を掛けない。
/// 下は右下の角のアプリ名(`ShareCardAppMark.cornerFrame`)と箱が重ならない広さを空ける。
enum ShareCardInsets {
    static func photoContent(_ size: ShareCardSize) -> EdgeInsets {
        switch size {
        case .story: EdgeInsets(top: 52, leading: 18, bottom: 96, trailing: 18)
        case .square: EdgeInsets(top: 14, leading: 16, bottom: 44, trailing: 16)
        }
    }

    /// 形と箱を並べる範囲(カードのpt)。7つの位置(`ShareCardPlacement`)はこの範囲の中で寄せる。
    static func photoContentArea(_ size: ShareCardSize) -> CGRect {
        let insets = photoContent(size)
        let cardSize = size.pointSize
        return CGRect(
            x: insets.leading, y: insets.top,
            width: cardSize.width - insets.leading - insets.trailing, height: cardSize.height - insets.top - insets.bottom
        )
    }
}

extension ShareCardAppMark {
    /// 角に置くアプリ名の大きさ。1.8.0 (10)で「もっと端でいい」との声から、箱の下の行をやめて角に小さめに置く。
    static func logoSize(for size: ShareCardSize) -> CGFloat {
        switch size {
        case .story: 24
        case .square: 20
        }
    }

    /// カードの端からアプリ名までの余白。
    static func margin(for size: ShareCardSize) -> CGFloat {
        switch size {
        case .story: 12
        case .square: 10
        }
    }

    /// 写真の上に置いたアプリ名(白い札)のおおよその枠。右下・右上・左下の角に置いた位置で返す。
    /// 箱と重なるかを決めるだけなので、字の幅は1文字あたりロゴの約0.6倍とみて少し広めに取る。
    static func cornerFrame(_ corner: ShareCardLogoCorner, size: ShareCardSize) -> CGRect {
        let cardSize = size.pointSize
        let logoSize = logoSize(for: size)
        let margin = margin(for: size)
        let width = logoSize * (1 + 0.2 + 0.4 + 4 * 0.6) + 8
        let height = logoSize * 1.3
        let y = corner == .topTrailing ? margin : cardSize.height - margin - height
        let x = corner == .bottomLeading ? margin : cardSize.width - margin - width
        return CGRect(x: x, y: y, width: width, height: height)
    }
}

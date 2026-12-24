import SwiftUI
import UIKit

/// カードの中の地図。本物の地図があれば薄く敷き、その上に区画を塗ったシルエットを重ねる。
///
/// 本物の地図が無い(撮っている途中・撮れなかった)ときは、図形だけの地図にする。
/// どちらもシルエットは`box.contentRect`に描くので、地図が届いて描き直しても塗りの位置は動かない。
struct ShareMapCanvas: View {
    let map: SilhouetteMap?
    let visitedCodes: Set<String>
    /// 強く示す区画(都道府県の「全国の都道府県」のその県)。
    var emphasizedCodes: Set<String> = []
    let box: ShareCardMapBox
    let backdrop: ShareMapBackdrop?
    /// 区画の隙間を埋める縁取りの太さ(`SilhouetteMapView.outlineWidth`)。
    var outlineWidth: CGFloat = 0.6
    /// 地図を読み込めなかったときに代わりに出すアイコン。
    var placeholderSystemImage = "map.fill"
    /// 枠の角の丸み。カードの地図枠(`popCard`)と同じにする。0なら丸めない(カード全体に敷くとき)。
    var cornerRadius: CGFloat = Pop.cornerRadius
    /// 写真の上に描くとき。未訪問は線だけにして写真を透かす(`backdrop`は使わない)。
    var isOverPhoto = false
    /// 写真の上に描くときの形の描き方。箱の見た目に合わせる(`ShareCardBoxStyle.silhouetteStyle`)。
    var overPhotoStyle: SilhouetteMapView.Style = .overPhoto

    var body: some View {
        ZStack(alignment: .topLeading) {
            if let map {
                let contentRect = box.contentRect(aspectRatio: map.aspectRatio)
                if let backdrop {
                    placed(backdrop.main, in: CGRect(origin: .zero, size: box.size))
                    if let inset = backdrop.inset, let insetFrame = map.insetFrame {
                        let insetBox = ShareMapSnapshotGeometry.rect(insetFrame, in: contentRect)
                        placed(inset, in: insetBox)
                    }
                }
                SilhouetteMapView(
                    map: map, visitedCodes: visitedCodes, emphasizedCodes: emphasizedCodes, outlineWidth: outlineWidth,
                    style: isOverPhoto ? overPhotoStyle : (backdrop == nil ? .solid : .overMap)
                )
                .frame(width: contentRect.width, height: contentRect.height)
                .offset(x: contentRect.minX, y: contentRect.minY)
            } else {
                Image(systemName: placeholderSystemImage)
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(isOverPhoto ? Color.white.opacity(0.8) : Pop.theme.opacity(0.5))
                    .frame(width: box.size.width, height: box.size.height)
            }
        }
        .frame(width: box.size.width, height: box.size.height, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// 撮った地図を`container`(枠の中の位置)に置いて、薄くする。下地は白にして、カードの地の色を透かさない。
    private func placed(_ snapshot: ShareMapSnapshotImage, in container: CGRect) -> some View {
        Image(uiImage: snapshot.image)
            .resizable()
            .frame(width: snapshot.frame.width, height: snapshot.frame.height)
            .offset(x: snapshot.frame.minX, y: snapshot.frame.minY)
            .frame(width: container.width, height: container.height, alignment: .topLeading)
            .opacity(ShareMapSnapshotStore.mapOpacity)
            .background(Color.white)
            .clipped()
            .offset(x: container.minX, y: container.minY)
    }
}

/// 写真の上に描く地図。与えられた広さいっぱいに、縦横比を保って区画を塗る(本物の地図は敷かない)。
/// 1.8.0 (14)から、どの区画も白い線で輪郭を描き、訪れた所だけを塗るくっきりした線画にする(`SilhouetteMapView.Style.lineArt`)。
/// 黒の線の箱のときだけ線を黒にする(明るい写真の上で白い線が見えないため)。
/// 旅の写真の県のカードは、区画の境を描かず外形だけにする(`drawsOuterOutlineOnly`、1.8.0 (18))。
struct ShareCardPhotoMap: View {
    let map: SilhouetteMap?
    let visitedCodes: Set<String>
    var emphasizedCodes: Set<String> = []
    var outlineWidth: CGFloat = 0.6
    var placeholderSystemImage = "map.fill"
    var lineColor: Color = .white
    var drawsOuterOutlineOnly = false

    var body: some View {
        GeometryReader { proxy in
            ShareMapCanvas(
                map: map, visitedCodes: visitedCodes, emphasizedCodes: emphasizedCodes,
                box: ShareCardMapBox(width: proxy.size.width, height: proxy.size.height, padding: 0, bottomPadding: 0),
                backdrop: nil, outlineWidth: outlineWidth, placeholderSystemImage: placeholderSystemImage,
                cornerRadius: 0, isOverPhoto: true,
                overPhotoStyle: drawsOuterOutlineOnly ? .outerLineArt(line: lineColor) : .lineArt(line: lineColor)
            )
        }
    }
}

/// 箱の中の名前に添える小さな形と、ステッカーの形。与えられた広さに縦横比を保って収める。
/// 描き方は箱の見た目に合わせる。「県の中の位置」は塗らない区画を薄く塗りつぶす。
struct ShareCardShapeView: View {
    let shape: ShareCardShape
    let boxStyle: ShareCardBoxStyle
    /// くっきりした線画で描くときの線の色(写真の上の大きな形と線の地図、1.8.0 (14))。nilなら箱の見た目に合わせた描き方。
    var lineArtColor: Color? = nil

    var body: some View {
        if let map = shape.map {
            SilhouetteMapView(
                map: map, visitedCodes: shape.filledCodes, emphasizedCodes: shape.emphasizedCodes,
                // 小さく描くので、区画の隙間が見えないよう縁取りを細くしすぎない。
                outlineWidth: max(shape.outlineWidth, 0.5),
                style: style
            )
            .overlay {
                if let pin = shape.pin {
                    GeometryReader { proxy in
                        // 形は縦横比を保って枠の真ん中に収まる(`SilhouetteShape`)ので、ピンも同じ収め方で置く。
                        let fitted = CGRect(origin: .zero, size: proxy.size).fitted(aspectRatio: map.aspectRatio)
                        let height = ShareCardMapPin.height(forShapeSide: min(fitted.width, fitted.height))
                        ShareCardMapPin(height: height)
                            .position(
                                x: fitted.minX + pin.x * fitted.width,
                                // ピンの先(下の尖り)を重心に合わせる。
                                y: fitted.minY + pin.y * fitted.height - height / 2
                            )
                    }
                }
            }
        } else {
            Image(systemName: shape.placeholderSystemImage)
                .resizable()
                .scaledToFit()
                .padding(4)
                .foregroundStyle(boxStyle.primary(Pop.theme))
                .accessibilityHidden(true)
        }
    }

    private var style: SilhouetteMapView.Style {
        if let lineArtColor {
            return shape.drawsOuterOutlineOnly ? .outerLineArt(line: lineArtColor) : .lineArt(line: lineArtColor)
        }
        return shape.isLocation ? .location(context: boxStyle.locationContext) : boxStyle.silhouetteStyle
    }

    /// 形を`side`四方に収める大きさ。細長い形でも小さくなりすぎないよう、縦横比を少しだけ丸める。
    static func frameSize(for shape: ShareCardShape, side: CGFloat) -> CGSize {
        let aspectRatio = shape.map?.aspectRatio ?? 1
        if aspectRatio >= 1 {
            return CGSize(width: side, height: side / min(aspectRatio, 2.2))
        }
        return CGSize(width: side * max(aspectRatio, 0.45), height: side)
    }
}

/// 「県の中の位置」でその街に立てる、地図アプリのような小さなピン(1.8.0 (17))。アプリの色の涙形に白い縁取りと白い点。
/// 下の尖りが場所を指す。写真の上でも分かるよう、ごく軽い影を落とす。
struct ShareCardMapPin: View {
    let height: CGFloat

    /// 形の短い辺に対するピンの高さ。小さな「文章の横」の形でも見え、大きな形では大きくなりすぎない範囲に収める。
    static func height(forShapeSide side: CGFloat) -> CGFloat {
        min(max(side * 0.14, 11), 34)
    }

    var body: some View {
        let width = height * 0.72
        ZStack {
            ShareCardPinShape()
                .fill(Pop.theme)
            ShareCardPinShape()
                .stroke(Color.white, style: StrokeStyle(lineWidth: max(height * 0.08, 1.2), lineJoin: .round))
            Circle()
                .fill(Color.white)
                .frame(width: width * 0.36, height: width * 0.36)
                .offset(y: -(height - width) / 2)
        }
        .frame(width: width, height: height)
        .shadow(color: .black.opacity(0.3), radius: max(height * 0.06, 1), y: max(height * 0.03, 0.5))
        .accessibilityHidden(true)
    }
}

/// ピンの涙形。上は丸く、下に向かって細くなり、下の端の1点で終わる。
nonisolated private struct ShareCardPinShape: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = rect.width / 2
        let center = CGPoint(x: rect.midX, y: rect.minY + radius)
        let tip = CGPoint(x: rect.midX, y: rect.maxY)
        // 先端から円に引いた接線の接点は、真下の向き(π/2)から±acos(半径/距離)の所。右の接点から上を回って左の接点まで円をたどる。
        let distance = max(tip.y - center.y, radius)
        let spread = acos(radius / distance)
        let start = CGFloat.pi / 2 - spread
        let sweep = 2 * CGFloat.pi - 2 * spread
        let steps = 32
        var path = Path()
        path.move(to: tip)
        for step in 0...steps {
            let angle = start - sweep * CGFloat(step) / CGFloat(steps)
            path.addLine(to: CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle)))
        }
        path.closeSubpath()
        return path
    }
}

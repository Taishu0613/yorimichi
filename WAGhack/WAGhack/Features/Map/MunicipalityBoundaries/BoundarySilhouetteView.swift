import SwiftUI

/// 踏破率ヘッダーに添える小さな地図。訪問済みの区画を踏破率のバーと同じ色で塗る。
/// 日本地図(区画=都道府県)にも、都道府県の地図(区画=市区町村)にも使う。飾りなのでVoiceOverでは読み上げない。
struct SilhouetteMapView: View {
    let map: SilhouetteMap
    /// 塗る区画のコード。
    let visitedCodes: Set<String>
    /// 強く示す区画のコード。黄色で塗り、濃い線で縁取って一番上に描く(シェアの「全国の都道府県」でその県を示す、1.8.0 (7))。
    var emphasizedCodes: Set<String> = []
    /// 区画の隙間を埋める縁取りの太さ(pt)。シェア用のカードのように大きく描くときは、小さな区画が太って見えないよう細くする。
    var outlineWidth: CGFloat = 0.8
    var style: Style = .solid

    enum Style: Equatable {
        /// 未訪問を灰色で塗る(これまでの見た目)。
        case solid
        /// 本物の地図の上に重ねる(シェア用のカード)。未訪問は細い線とごく薄い色だけにして、下の地図を透かす。
        case overMap
        /// 写真の上に重ねる(シェア用のカード)。未訪問は線だけにして写真を透かし、訪問済みだけを塗る。
        /// どんな色の写真でも形が分かるよう、白い線に薄い影を落とす。
        case overPhoto
        /// 明るい写真の上(シェアの「黒い文字」)。未訪問は黒い線だけにする。
        case overLightPhoto
        /// 一回り大きな範囲の中の位置を示す(シェアの「県の中の位置」、1.8.0 (8))。塗らない区画は`context`の色で薄く塗りつぶし、
        /// 塗る区画はテーマ色に太めの縁取りを付ける。県の中の小さな町でも点として見えるようにするため。
        case location(context: Color)
        /// くっきりした線画(シェアの写真・動画の上の大きな形と線の地図、1.8.0 (14))。どの区画も`line`の色の細い線で輪郭を描き、
        /// 塗る区画だけをテーマ色で塗る。半透明の塊(「県の中の位置」の薄い塗り)は使わない(「ロック画面の時計みたい」との声から)。
        case lineArt(line: Color)
        /// 区画の境の線を描かない線画(シェアの「都道府県だけ」、1.8.0 (15))。塗る区画はテーマ色で塗り、全体の外形だけを`line`の色で描く。
        /// 1.8.0 (19)から「県の中の位置」(市区町村の線オフ)にも使う。外形はすべての区画をまとめた形なので、県の外形と、その街の塗りだけになる。
        case outerLineArt(line: Color)
    }

    var body: some View {
        // 区画ごとにShapeを分けると数十〜百数十個の描画になるため、未訪問・訪問済みの2枚にまとめる。
        let visited = SilhouetteShape(rings: map.areas.filter { visitedCodes.contains($0.code) }.flatMap(\.rings), aspectRatio: map.aspectRatio)
        let unvisited = SilhouetteShape(rings: map.areas.filter { !visitedCodes.contains($0.code) }.flatMap(\.rings), aspectRatio: map.aspectRatio)
        ZStack {
            switch style {
            case .solid:
                // `.secondary`は色自体が半透明で、塗りと縁取りが重なる縁だけ濃くなるため、不透明な灰色で描いてからまとめて薄くする。
                outlined(unvisited, color: .gray)
                    .compositingGroup()
                    .opacity(0.45)
                outlined(visited, color: .teal)
            case .overMap:
                unvisited
                    .fill(Color.gray.opacity(0.08))
                    .overlay {
                        unvisited.stroke(Color.gray.opacity(0.55), style: StrokeStyle(lineWidth: max(outlineWidth, 0.4), lineJoin: .round))
                    }
                // 地名がうっすら透けるよう少しだけ透かす。重なる縁が濃くならないよう、まとめてから薄くする。
                outlined(visited, color: .teal)
                    .compositingGroup()
                    .opacity(0.82)
            case .overPhoto:
                ZStack {
                    unvisited.stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: max(outlineWidth, 0.8), lineJoin: .round))
                    outlined(visited, color: .teal)
                        .compositingGroup()
                        .opacity(0.88)
                }
                .shadow(color: .black.opacity(0.35), radius: 1.5, y: 0.5)
            case .overLightPhoto:
                ZStack {
                    unvisited.stroke(Color.black.opacity(0.85), style: StrokeStyle(lineWidth: max(outlineWidth, 0.8), lineJoin: .round))
                    outlined(visited, color: .teal)
                }
            case .location(let context):
                // 区画の縁が重なって濃くならないよう、不透明な色で描いてからまとめて薄くする。
                outlined(unvisited, color: context)
                    .compositingGroup()
                    .opacity(0.42)
                visited
                    .fill(Color.teal)
                    .overlay {
                        // 日本地図の中の小さな県でも目に入るよう、太い縁取りで一回り大きく見せる。
                        visited.stroke(Color.teal, style: StrokeStyle(lineWidth: max(outlineWidth * 4, 3), lineJoin: .round))
                    }
            case .lineArt(let line):
                let all = SilhouetteShape(rings: map.areas.flatMap(\.rings), aspectRatio: map.aspectRatio)
                ZStack {
                    outlined(visited, color: .teal)
                    all.stroke(line, style: StrokeStyle(lineWidth: max(outlineWidth * 1.5, 0.6), lineJoin: .round))
                }
                // 明るい写真の上でも白い線が分かるよう、ごく軽い影だけを落とす(暗くする処理はしない)。
                .shadow(color: .black.opacity(line == .white ? 0.3 : 0), radius: 1, y: 0.5)
            case .outerLineArt(let line):
                // 区画を1つの形にまとめてから外形だけを描く(`MergedSilhouetteShape`)。区画を重ねて塗ると、境の隙間が線のように透けるため。
                // 外形はすべての区画、塗りは塗る区画だけ(すべてを塗る「都道府県だけ」では同じ形になる)。
                let seamWidth = max(outlineWidth * 5, 2.5)
                let outline = MergedSilhouetteShape(rings: map.areas.flatMap(\.rings), aspectRatio: map.aspectRatio, seamWidth: seamWidth)
                let filled = MergedSilhouetteShape(
                    rings: map.areas.filter { visitedCodes.contains($0.code) }.flatMap(\.rings), aspectRatio: map.aspectRatio,
                    seamWidth: seamWidth
                )
                ZStack {
                    filled.fill(Color.teal)
                    outline.stroke(line, style: StrokeStyle(lineWidth: max(outlineWidth * 1.5, 0.6) * 2, lineJoin: .round))
                }
                .compositingGroup()
                .shadow(color: .black.opacity(line == .white ? 0.3 : 0), radius: 1, y: 0.5)
            }
            if !emphasizedCodes.isEmpty {
                let emphasized = SilhouetteShape(
                    rings: map.areas.filter { emphasizedCodes.contains($0.code) }.flatMap(\.rings), aspectRatio: map.aspectRatio
                )
                emphasized
                    .fill(Pop.yellow)
                    .overlay {
                        emphasized.stroke(Pop.inkOnAccent, style: StrokeStyle(lineWidth: max(outlineWidth * 2.5, 1), lineJoin: .round))
                    }
            }
            if let insetFrame = map.insetFrame {
                InsetFrameShape(frame: insetFrame, aspectRatio: map.aspectRatio)
                    .stroke(insetFrameStyle, lineWidth: style == .solid ? 0.5 : 1)
            }
        }
        .accessibilityHidden(true)
    }

    /// 沖縄の小窓の囲みの色。写真の上では白にする。
    private var insetFrameStyle: AnyShapeStyle {
        switch style {
        case .solid: AnyShapeStyle(.secondary)
        case .overMap: AnyShapeStyle(Pop.border)
        case .overPhoto: AnyShapeStyle(Color.white.opacity(0.9))
        case .overLightPhoto: AnyShapeStyle(Color.black.opacity(0.85))
        case .location(let context): AnyShapeStyle(context.opacity(0.6))
        case .lineArt(let line), .outerLineArt(let line): AnyShapeStyle(line)
        }
    }

    /// 区画ごとに別々に間引いて角を丸めているため(丸めると形がわずかに内側へ縮む)、隣り合う区画の間に隙間ができる。
    /// 同じ色の線で縁取って隙間を埋める。
    private func outlined(_ shape: SilhouetteShape, color: Color) -> some View {
        shape
            .fill(color)
            .overlay {
                shape.stroke(color, style: StrokeStyle(lineWidth: outlineWidth, lineJoin: .round))
            }
    }
}

/// 市区町村詳細で大きく描く、形の縁取りだけの表示。
/// その画面の主役の市区町村なので、訪問済みかどうかに関わらずアプリのテーマ色で描く。飾りなのでVoiceOverでは読み上げない。
struct SilhouetteOutlineView: View {
    let map: SilhouetteMap

    var body: some View {
        SilhouetteShape(rings: map.areas.flatMap(\.rings), aspectRatio: map.aspectRatio)
            .stroke(.teal, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            // ページから少し浮いて見えるよう、線と同じ色のごく淡い影を落とす。
            .shadow(color: .teal.opacity(0.3), radius: 6, y: 3)
            // 太い線が枠の端で切れないよう、線の太さの半分以上内側に収める。
            .padding(2)
            .accessibilityHidden(true)
    }
}

/// 日本地図の沖縄の小窓を囲む角丸の枠。本体と縮尺が違うことを示す。
private struct InsetFrameShape: Shape {
    let frame: CGRect
    let aspectRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let fitted = rect.fitted(aspectRatio: aspectRatio)
        let insetRect = CGRect(
            x: fitted.minX + frame.minX * fitted.width,
            y: fitted.minY + frame.minY * fitted.height,
            width: frame.width * fitted.width,
            height: frame.height * fitted.height
        )
        return Path(roundedRect: insetRect, cornerRadius: 2)
    }
}

/// 区画をまとめた1つの形(シェアの「都道府県だけ」、1.8.0 (15))。外形を線で描いても区画の境が出ないようにする。
///
/// 区画は別々に間引いて角を丸めているので、隣どうしの間に細い隙間がある。輪を`seamWidth`の太さでなぞった形を足してから
/// 1つにまとめ(`CGPath.union`)、隙間を埋める。外へも`seamWidth`の半分だけ太るが、カードに描く大きさでは見分けがつかない。
struct MergedSilhouetteShape: Shape {
    let rings: [[CGPoint]]
    let aspectRatio: CGFloat
    let seamWidth: CGFloat

    func path(in rect: CGRect) -> Path {
        let areas = SilhouetteShape(rings: rings, aspectRatio: aspectRatio).path(in: rect).cgPath
        let seams = areas.copy(strokingWithWidth: seamWidth, lineCap: .round, lineJoin: .round, miterLimit: 10)
        return Path(areas.union(seams))
    }
}

/// 0〜1に正規化した輪を、縦横比を保ったまま枠の中央に収めて描く。
///
/// 頂点をそのまま直線で結ばず、隣り合う頂点の中点どうしを頂点を制御点とする曲線でつなぐ。
/// 間引いてできた尖った角が丸くなり、粗い形でも柔らかく見える。
struct SilhouetteShape: Shape {
    let rings: [[CGPoint]]
    let aspectRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let fitted = rect.fitted(aspectRatio: aspectRatio)
        var path = Path()
        for ring in rings {
            addSmoothedRing(ring.map { point in
                CGPoint(x: fitted.minX + point.x * fitted.width, y: fitted.minY + point.y * fitted.height)
            }, to: &path)
        }
        return path
    }

    private func addSmoothedRing(_ ring: [CGPoint], to path: inout Path) {
        // 輪は始点=終点で閉じているので、重複する終点を除いた頂点で一周する。
        var vertices = ring
        if vertices.count > 1, vertices.first == vertices.last {
            vertices.removeLast()
        }
        guard vertices.count >= 3 else { return }

        func midpoint(_ index: Int) -> CGPoint {
            let current = vertices[index]
            let next = vertices[(index + 1) % vertices.count]
            return CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
        }

        path.move(to: midpoint(vertices.count - 1))
        for index in vertices.indices {
            path.addQuadCurve(to: midpoint(index), control: vertices[index])
        }
        path.closeSubpath()
    }
}

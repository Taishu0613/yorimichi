import SwiftUI

extension View {
    /// カードの中の箱。`app`は`popCard`(白い箱・テーマ色の枠・ずらした影)、線の版は背景を透明にして枠だけを引く。
    ///
    /// 白の線は明るい写真の上でも字と枠が読めるよう、中身ごと薄い影を落とす(`compositingGroup`で箱全体を1枚にしてから)。
    /// 写真そのものは暗くしない(1.8.0 (8)のグラデーションは「アプリの画像感が強くなる」との声で(9)でやめた)。
    @ViewBuilder
    func shareCardBox(
        _ style: ShareCardBoxStyle,
        fill: Color = Pop.card,
        shadow: Color = Pop.shadow,
        cornerRadius: CGFloat = Pop.cornerRadius,
        shadowOffset: CGFloat = 4
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        switch style {
        case .app:
            popCard(fill: fill, shadow: shadow, cornerRadius: cornerRadius, shadowOffset: shadowOffset)
        case .whiteLine:
            overlay(shape.stroke(Color.white, lineWidth: 2))
                .compositingGroup()
                .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
        case .blackLine:
            overlay(shape.stroke(Color.black, lineWidth: 2))
        }
    }
}

/// 写真を敷いたカードの並び。ポリゴン「大きく」なら上に大きなポリゴン、その下に箱(1.8.0 (10))。それ以外は箱だけ(1.8.0 (11))。
///
/// ポリゴンと箱はひとまとまりにして、7つの位置(`ShareCardPlacement`)のどれかに寄せ、指で動かした分(`ShareCardPosition.offset`)だけずらす。
/// - ポリゴンは高さを並べる範囲の`polygonHeightRatio`までにし、ピンチの倍率(`polygonScale`)を掛ける。箱が長い(本文の長い豆知識)ときは
///   残りの広さまで縮む(`minimumPolygonHeight`は下回らない)。箱は中身の高さのまま(本文が長ければ伸びる)。
/// - 四隅に寄せるときは、まとまりを少し小さめの幅(`cornerWidthRatio`)にして角に寄せる。
/// 箱の枠は`ShareCardBoxBoundsKey`で`ShareCardCanvas`に渡し、アプリ名を箱と重ならない角に置くのに使う。
/// まとまりの枠は`ShareCardGroupFrameKey`でシェア画面のプレビューに渡し、ドラッグを離したときの吸い付きに使う。
struct ShareCardPhotoComposition<Polygon: View, Box: View>: View {
    let model: ShareCardModel
    var spacing: CGFloat = 10
    /// ポリゴンに残す最低限の高さ。本文の長い豆知識でも形が消えないようにする(`TriviaShareCardView`は収まらなければ本文を小さくする)。
    var minimumPolygonHeight: CGFloat = 0
    @ViewBuilder let polygon: () -> Polygon
    @ViewBuilder let box: () -> Box

    /// 並べる範囲の高さに対する、ポリゴンの高さの上限(ピンチで0.6〜1.4倍)。
    static var polygonHeightRatio: CGFloat { 0.6 }
    /// 四隅に寄せるときの、並べる範囲の幅に対するまとまりの幅。
    static var cornerWidthRatio: CGFloat { 0.75 }

    var body: some View {
        let size = model.size
        let position = model.position
        let area = ShareCardInsets.photoContentArea(size)
        let polygonHeight = area.height * Self.polygonHeightRatio * position.polygonScale
        VStack(alignment: position.placement.horizontalAlignment, spacing: spacing) {
            if model.showsLargePolygon {
                polygon()
                    .frame(maxWidth: .infinity, minHeight: min(minimumPolygonHeight, polygonHeight), maxHeight: polygonHeight)
            }
            box()
                .layoutPriority(1)
                .anchorPreference(key: ShareCardBoxBoundsKey.self, value: .bounds) { $0 }
        }
        .frame(maxWidth: position.placement.isCorner ? area.width * Self.cornerWidthRatio : .infinity)
        .background {
            GeometryReader { proxy in
                Color.clear.preference(key: ShareCardGroupFrameKey.self, value: proxy.frame(in: .named(ShareCardCanvas.coordinateSpace)))
            }
        }
        .offset(position.offset)
        // 大きさはカード(`ShareCardSize.pointSize`)の枠から受け取る。ここで高さを決めないのは、豆知識のカードが
        // `ViewThatFits`で本文の大きさを選ぶとき、この並びの本来の高さで収まるかを見るため。
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: position.placement.alignment)
        .padding(ShareCardInsets.photoContent(size))
    }
}

/// 写真を敷いたカードの箱の枠。アプリ名を箱と重ならない角に置くため(`ShareCardLogoCorner`)。
struct ShareCardBoxBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// 写真を敷いたカードの、ポリゴンと箱のまとまりの枠(カードのpt、指でずらした後)。
/// 豆知識のカードは`ViewThatFits`で同じ並びを何度か組むので、描いたもの(最後に届いた値ではなく、空でない最初の値)を使う。
struct ShareCardGroupFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = value ?? nextValue()
    }
}

/// 写真の上に大きく描く街の形(初訪問・豆知識、1.8.0 (10))。与えられた広さに縦横比を保って収める。
/// 「県の中の位置」なら県の形の中でその街を塗る(`ShareCardShapeView`)。
struct ShareCardPhotoShape: View {
    let shape: ShareCardShape
    let boxStyle: ShareCardBoxStyle

    var body: some View {
        GeometryReader { proxy in
            let fitted = Self.fittedSize(aspectRatio: shape.map?.aspectRatio ?? 1, in: proxy.size)
            ShareCardShapeView(shape: shape, boxStyle: boxStyle)
                .frame(width: fitted.width, height: fitted.height)
                .frame(width: proxy.size.width, height: proxy.size.height)
        }
    }

    static func fittedSize(aspectRatio: CGFloat, in container: CGSize) -> CGSize {
        guard aspectRatio > 0, container.width > 0, container.height > 0 else { return .zero }
        if container.width / container.height > aspectRatio {
            return CGSize(width: container.height * aspectRatio, height: container.height)
        }
        return CGSize(width: container.width, height: container.width / aspectRatio)
    }
}

/// 小さい箱の細い進み具合の棒。`PopProgressBar`は文字の大きさに合わせた太さで細くできないため、カード用に描く。
struct ShareCardThinProgressBar: View {
    let fraction: Double
    let style: ShareCardBoxStyle
    var height: CGFloat = 5

    var body: some View {
        let clamped = min(max(fraction, 0), 1)
        Capsule()
            .fill(style.progressTrack)
            .overlay(alignment: .leading) {
                GeometryReader { proxy in
                    Capsule()
                        .fill(style.progressFill)
                        .frame(width: proxy.size.width * clamped)
                }
            }
            .clipShape(Capsule())
            .frame(height: height)
    }
}

/// 箱の中で名前の左に添える小さな形(`ShareCardModel.boxShape`)。
struct ShareCardBoxShape: View {
    let shape: ShareCardShape
    let boxStyle: ShareCardBoxStyle
    let side: CGFloat

    var body: some View {
        let size = ShareCardShapeView.frameSize(for: shape, side: side)
        ShareCardShapeView(shape: shape, boxStyle: boxStyle)
            .frame(width: size.width, height: size.height)
    }
}

/// ポリゴン「文章の横」(1.8.0 (11))。箱の中の名前・見出しの左に、中くらいの形を添える。形が無ければ中身だけ。
struct ShareCardBesideShape<Content: View>: View {
    let shape: ShareCardShape?
    let boxStyle: ShareCardBoxStyle
    /// 形を収める四方の大きさ。
    let side: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        if let shape {
            HStack(alignment: .center, spacing: max(6, side * 0.16)) {
                ShareCardBoxShape(shape: shape, boxStyle: boxStyle, side: side)
                content()
            }
        } else {
            content()
        }
    }

    /// 形を添えたときに増える幅(幅を決めている小さい箱で、中身の幅を保つため)。
    static func extraWidth(shape: ShareCardShape?, side: CGFloat) -> CGFloat {
        guard let shape else { return 0 }
        return ShareCardShapeView.frameSize(for: shape, side: side).width + max(6, side * 0.16)
    }
}

/// 箱の中の札(都道府県・訪問の印・達成の札、1.8.0 (12))。
///
/// アプリの色は`PopPill`(塗りと縁)のまま。白の線・黒の線は「写真の上で箱全体を1色にそろえたい」との声から、
/// 塗りをやめて箱と同じ色の字と細い線にする(白い字の箱に水色の札だけが浮かないように)。
struct ShareCardPill: View {
    let text: String
    let systemImage: String
    let fill: Color
    let boxStyle: ShareCardBoxStyle

    var body: some View {
        switch boxStyle {
        case .app:
            PopPill(text: text, systemImage: systemImage, fill: fill)
        case .whiteLine, .blackLine:
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .accessibilityHidden(true)
                Text(text)
            }
            .font(.caption.weight(.heavy))
            .foregroundStyle(boxStyle.primary())
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .overlay(Capsule().stroke(boxStyle.primary(), lineWidth: 1))
        }
    }
}

/// 豆知識の見出しの丸いアイコン。アプリの色は`PopIconBadge`のまま、線の版は札(`ShareCardPill`)と同じく塗らずに箱の色の線で描く。
struct ShareCardIconBadge: View {
    let systemImage: String
    let fill: Color
    let foreground: Color
    let size: CGFloat
    let boxStyle: ShareCardBoxStyle

    var body: some View {
        switch boxStyle {
        case .app:
            PopIconBadge(systemImage: systemImage, fill: fill, foreground: foreground, size: size)
        case .whiteLine, .blackLine:
            Image(systemName: systemImage)
                .font(.system(size: size * 0.45, weight: .bold))
                .foregroundStyle(boxStyle.primary())
                .frame(width: size, height: size)
                .overlay(Circle().stroke(boxStyle.primary(), lineWidth: 1))
                .accessibilityHidden(true)
        }
    }
}

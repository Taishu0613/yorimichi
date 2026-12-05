import SwiftUI

extension View {
    /// カードの中の箱。`app`は`popCard`(白い箱・テーマ色の枠・ずらした影)、線の版は背景を透明にして枠だけを引く。
    ///
    /// 白の線は明るい写真の上でも字と枠が読めるよう、中身ごと薄い影を落とす(`compositingGroup`で箱全体を1枚にしてから)。
    /// 写真そのものは暗くしない(1.8.0 (8)のグラデーションは「アプリの画像感が強くなる」との声で(9)でやめた)。
    /// 枠線「なし」(1.8.0 (13)、環境の`shareCardBorder`)なら線だけを消す。アプリの色は塗りと影の箱のまま、線の版は文字だけが写真に乗る。
    func shareCardBox(
        _ style: ShareCardBoxStyle,
        fill: Color = Pop.card,
        shadow: Color = Pop.shadow,
        cornerRadius: CGFloat = Pop.cornerRadius,
        shadowOffset: CGFloat = 4
    ) -> some View {
        modifier(ShareCardBoxModifier(style: style, fill: fill, shadow: shadow, cornerRadius: cornerRadius, shadowOffset: shadowOffset))
    }
}

/// `shareCardBox`の中身。枠線のあり・なしを環境から読むため、修飾子にしている。
private struct ShareCardBoxModifier: ViewModifier {
    let style: ShareCardBoxStyle
    let fill: Color
    let shadow: Color
    let cornerRadius: CGFloat
    let shadowOffset: CGFloat
    @Environment(\.shareCardBorder) private var border

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let showsBorder = border == .shown
        switch style {
        case .app:
            if showsBorder {
                content.popCard(fill: fill, shadow: shadow, cornerRadius: cornerRadius, shadowOffset: shadowOffset)
            } else {
                // `popCard`から枠の線だけを除いたもの。
                content
                    .background(fill, in: shape)
                    .background(shape.fill(shadow).offset(x: shadowOffset, y: shadowOffset))
            }
        case .whiteLine:
            content
                .overlay {
                    if showsBorder { shape.stroke(Color.white, lineWidth: 2) }
                }
                .compositingGroup()
                .shadow(color: .black.opacity(0.45), radius: 2.5, y: 1)
        case .blackLine:
            content
                .overlay {
                    if showsBorder { shape.stroke(Color.black, lineWidth: 2) }
                }
        }
    }
}

/// カードの見出し(市区町村名・スポット名など)。ゴシックは`MarkerHeading`のまま、明朝は横に詰めた太い明朝にする(1.8.0 (13))。
/// 書体は環境の`shareCardTypeface`から読む(`ShareCardCanvas`が入れる)。蛍光ペンの帯は`MarkerHeading`と同じ形。
struct ShareCardHeading: View {
    let text: String
    let size: CGFloat
    let marker: Color
    let foreground: Color
    @Environment(\.shareCardTypeface) private var typeface

    init(_ text: String, size: CGFloat = 21, marker: Color = Pop.yellow, foreground: Color = Pop.ink) {
        self.text = text
        self.size = size
        self.marker = marker
        self.foreground = foreground
    }

    var body: some View {
        switch typeface {
        case .gothic:
            MarkerHeading(text, size: size, marker: marker, foreground: foreground)
        case .mincho:
            Text(text)
                .font(typeface.heading(size: size))
                .tracking(typeface.headingTracking(size: size))
                .foregroundStyle(foreground)
                .background(alignment: .bottom) {
                    Capsule()
                        .fill(marker)
                        .frame(height: size * 0.42)
                        .padding(.horizontal, -5)
                        .rotationEffect(.degrees(-1.5))
                        .offset(y: -1)
                }
                .accessibilityAddTraits(.isHeader)
        }
    }
}

/// 名前のすぐ上の行に、少し小さめの普通の字で書く都道府県(1.8.0 (13)で札をやめた)。豆知識では「· 訪問済み」なども同じ行に続ける。
/// 色は箱の字と同じ。空なら何も描かない。
struct ShareCardSubheading: View {
    let text: String
    let size: CGFloat
    let color: Color
    @Environment(\.shareCardTypeface) private var typeface

    var body: some View {
        if !text.isEmpty {
            // 「…」で切らない(1.8.1 (4)、`ShareCardFittingText`)。
            ShareCardFittingText { scale in
                Text(text)
                    .font(typeface.body(size: size * scale, weight: .bold))
                    .foregroundStyle(color)
            }
        }
    }
}

/// 写真を敷いたカードの並び。ポリゴン「大きく」なら上に大きなポリゴン、その下に箱(1.8.0 (10))。それ以外は箱だけ(1.8.0 (11))。
///
/// ポリゴン「大きく」の並びは3つ(`ShareCardStacking`、1.8.0 (17))。
/// - 上下: 上にポリゴン、下に箱((16)までの並び)。
/// - 左右: 左にポリゴン、右に箱。ポリゴンの幅は並べる範囲の`sideWidthRatio`まで(箱の幅が決まっていれば残りの幅)。
/// - 重ねる: ポリゴンを並べる範囲の真ん中に大きく敷き、その上に箱。
/// ポリゴンと箱(重ねるなら箱だけ)はひとまとまりにして、7つの位置(`ShareCardPlacement`)のどれかに寄せる。
/// 指で動かした分は、箱は`ShareCardPosition.offset`、ポリゴンは`ShareCardPosition.polygonOffset`で別々にずらす(1.8.0 (17))。
/// - ポリゴンは高さを並べる範囲の`polygonHeightRatio`までにし、ピンチの倍率(`polygonScale`)を掛ける。箱が長い(本文の長い豆知識)ときは
///   残りの広さまで縮む(`minimumPolygonHeight`は下回らない)。箱は中身の高さのまま(本文が長ければ伸びる)。
/// - 四隅に寄せるときは、まとまりを少し小さめの幅(`cornerWidthRatio`)にして角に寄せる。
/// 箱の枠は`ShareCardBoxBoundsKey`で`ShareCardCanvas`に渡し、アプリ名を箱と重ならない角に置くのに使う。
/// ポリゴンと箱の枠は`ShareCardPolygonFrameKey`・`ShareCardTextFrameKey`でシェア画面のプレビューに渡し、
/// 触った方を動かすのと、離したときの吸い付きに使う。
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
    /// 左右に並べるときの、並べる範囲の幅に対するポリゴンの幅の上限。
    static var sideWidthRatio: CGFloat { 0.4 }
    /// 左右に並べるときの、ポリゴンの最低限の幅(箱の幅が決まっている小さい箱でも形が消えないように)。
    static var minimumSideWidth: CGFloat { 60 }
    /// 重ねるときの、並べる範囲に対するポリゴンの大きさ。
    static var overlaidSizeRatio: CGFloat { 0.9 }

    /// 実際の並び。ポリゴン「大きく」でなければ箱だけなので、上下として扱う。
    private var stacking: ShareCardStacking {
        model.showsLargePolygon ? model.stacking : .stacked
    }

    var body: some View {
        let size = model.size
        let position = model.position
        let area = ShareCardInsets.photoContentArea(size)
        ZStack {
            if model.showsLargePolygon, stacking == .overlaid {
                // 箱の位置に関わらず、範囲の真ん中に大きく敷く。
                measuredPolygon
                    .frame(
                        width: area.width * Self.overlaidSizeRatio * position.polygonScale,
                        height: area.height * Self.overlaidSizeRatio * position.polygonScale
                    )
                    .scaleEffect(position.contentScale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            group(area: area, position: position)
                .frame(maxWidth: position.placement.isCorner ? area.width * Self.cornerWidthRatio : .infinity)
                // 動画のステッカーの大きさ(ピンチ、1.8.0 (14))。寄せた角・辺を基準に縮めるので、角に寄せたまま大きさだけが変わる。
                // 測った枠(`ShareCardTextFrameKey`など)にもこの倍率が入る(吸い付きを縮めた後の大きさで決めるため)。
                .scaleEffect(position.contentScale, anchor: position.placement.unitPoint)
                // 大きさはカード(`ShareCardSize.pointSize`)の枠から受け取る。ここで高さを決めないのは、豆知識のカードが
                // `ViewThatFits`で本文の大きさを選ぶとき、この並びの本来の高さで収まるかを見るため。
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: position.placement.alignment)
        }
        .padding(ShareCardInsets.photoContent(size))
    }

    @ViewBuilder
    private func group(area: CGRect, position: ShareCardPosition) -> some View {
        let polygonHeight = area.height * Self.polygonHeightRatio * position.polygonScale
        switch stacking {
        case .stacked:
            VStack(alignment: position.placement.horizontalAlignment, spacing: spacing) {
                if model.showsLargePolygon {
                    measuredPolygon
                        .frame(maxWidth: .infinity, minHeight: min(minimumPolygonHeight, polygonHeight), maxHeight: polygonHeight)
                }
                measuredBox
                    .layoutPriority(1)
            }
        case .sideBySide:
            // ポリゴンに優先度を付け、箱が縮められる幅を残して先に上限(`sideWidthRatio`)まで取らせる。箱は残りの幅になる。
            // 幅の決まった小さい箱は縮められないので、ポリゴンの方が残りの幅に縮む(`minimumSideWidth`までは保つ)。
            let sideWidth = area.width * Self.sideWidthRatio * position.polygonScale
            HStack(alignment: .center, spacing: spacing) {
                measuredPolygon
                    .frame(minWidth: min(Self.minimumSideWidth, sideWidth), idealWidth: sideWidth, maxWidth: sideWidth, maxHeight: polygonHeight * 0.6)
                    .layoutPriority(1)
                measuredBox
            }
        case .overlaid:
            measuredBox
        }
    }

    /// ポリゴン。指でずらした分(`polygonOffset`)だけずらし、ずらした後の枠をプレビューに渡す。
    private var measuredPolygon: some View {
        polygon()
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: ShareCardPolygonFrameKey.self, value: proxy.frame(in: .named(ShareCardCanvas.coordinateSpace)))
                }
            }
            .offset(model.position.polygonOffset)
    }

    /// 箱。指でずらした分(`offset`)だけずらし、ずらした後の枠をプレビューとアプリ名の置き場所に渡す。
    private var measuredBox: some View {
        box()
            .anchorPreference(key: ShareCardBoxBoundsKey.self, value: .bounds) { $0 }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: ShareCardTextFrameKey.self, value: proxy.frame(in: .named(ShareCardCanvas.coordinateSpace)))
                }
            }
            .offset(model.position.offset)
    }
}

/// 写真を敷いたカードの箱の枠。アプリ名を箱と重ならない角に置くため(`ShareCardLogoCorner`)。
struct ShareCardBoxBoundsKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

/// 写真を敷いたカードの、箱(テキストのまとまり)の枠(カードのpt、指でずらした後、1.8.0 (17))。
/// 豆知識のカードは`ViewThatFits`で同じ並びを何度か組むので、描いたもの(最後に届いた値ではなく、空でない最初の値)を使う。
struct ShareCardTextFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = value ?? nextValue()
    }
}

/// 写真を敷いたカードの、大きなポリゴンの枠(カードのpt、指でずらした後、1.8.0 (17))。ポリゴン「大きく」のときだけ届く。
struct ShareCardPolygonFrameKey: PreferenceKey {
    static let defaultValue: CGRect? = nil

    static func reduce(value: inout CGRect?, nextValue: () -> CGRect?) {
        value = value ?? nextValue()
    }
}

/// 写真の上に大きく描く街の形(初訪問・豆知識、1.8.0 (10))。与えられた広さに縦横比を保って収める。
/// 「県の中の位置」なら県の形の中でその街を塗る(`ShareCardShapeView`)。
/// 1.8.0 (14)から、半透明の白い塊をやめ、くっきりした線画(輪郭は白い線、その街はアプリの色)にする。黒の線の箱だけ線を黒に。
struct ShareCardPhotoShape: View {
    let shape: ShareCardShape
    let boxStyle: ShareCardBoxStyle

    var body: some View {
        GeometryReader { proxy in
            let fitted = Self.fittedSize(aspectRatio: shape.map?.aspectRatio ?? 1, in: proxy.size)
            ShareCardShapeView(shape: shape, boxStyle: boxStyle, lineArtColor: boxStyle == .blackLine ? .black : .white)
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

/// 箱の中の札(達成の札。都道府県・訪問の印は1.8.0 (13)で札をやめ、名前の上の行の字にした)。
///
/// アプリの色は`PopPill`(塗りと縁)のまま。白の線・黒の線は「写真の上で箱全体を1色にそろえたい」との声から、
/// 塗りをやめて箱と同じ色の字と細い線にする(白い字の箱に水色の札だけが浮かないように)。
struct ShareCardPill: View {
    let text: String
    let systemImage: String
    let fill: Color
    let boxStyle: ShareCardBoxStyle
    /// 枠線「なし」では、線の版の札も線を引かない(字とアイコンだけ)。
    @Environment(\.shareCardBorder) private var border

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
            .padding(.horizontal, border == .shown ? 10 : 0)
            .padding(.vertical, border == .shown ? 5 : 0)
            .overlay {
                if border == .shown { Capsule().stroke(boxStyle.primary(), lineWidth: 1) }
            }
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
    @Environment(\.shareCardBorder) private var border

    var body: some View {
        switch boxStyle {
        case .app:
            PopIconBadge(systemImage: systemImage, fill: fill, foreground: foreground, size: size)
        case .whiteLine, .blackLine:
            Image(systemName: systemImage)
                .font(.system(size: size * 0.45, weight: .bold))
                .foregroundStyle(boxStyle.primary())
                .frame(width: size, height: size)
                .overlay {
                    if border == .shown { Circle().stroke(boxStyle.primary(), lineWidth: 1) }
                }
                .accessibilityHidden(true)
        }
    }
}

import SwiftUI
import UIKit

/// 豆知識のシェア用カード(1.8.0 (6)の見た目)。怪奇・都市伝説は図鑑と同じ夜色のカードにし、「諸説あり」を添える。
///
/// - 写真なし: 上に市区町村の形(本物の地図を薄く敷く)と名前、下に話題のカード。
/// - 写真あり(1.8.0 (10)): 写真をカードいっぱいに(暗くせず)敷き、上にその街の形を大きく(「県の中の位置」なら県の形の中で塗る)、
///   その下に名前と話題の箱。(11)からポリゴン「文章の横」なら名前の左に形を中くらいで添え、「なし」なら箱だけ。標準は(9)の名前のパネルと話題のカード、小さい箱は見出し(話題＋名前)を1行にして余白と行間を詰める。
///
/// 本文は省略しない(1.8.0 (9))。長いときは箱が伸び、それでもカードに収まらないときだけ、本文の文字を少しずつ小さくして全文を入れる
/// (`textScales`を大きい順に試し、収まる最初の大きさで描く。どれも収まらなければいちばん小さい大きさ)。
struct TriviaShareCardView: View {
    let content: TriviaShareCardContent
    let map: SilhouetteMap?
    let highlightedCodes: Set<String>
    let model: ShareCardModel

    private var layout: ShareCardSize { model.size }
    private var backdrop: ShareMapBackdrop? { model.backdrop }
    private var photo: UIImage? { model.photo }
    private var boxStyle: ShareCardBoxStyle { model.effectiveBoxStyle }
    private var typeface: ShareCardTypeface { model.effectiveTypeface }
    private var isStory: Bool { layout == .story }

    /// 本文の文字の倍率。大きい順に試す。いちばん小さくても読める大きさ(縦長で約9pt)までにする。
    static let textScales: [CGFloat] = [1, 0.94, 0.88, 0.82, 0.76, 0.7, 0.64]

    var body: some View {
        ZStack {
            if let photo {
                ShareCardPhotoBackground(photo: photo, size: layout.pointSize)
            } else if !model.isVideoSticker {
                // 動画のステッカーは背景を透明にする(動画の上に重ねるため)。
                ShareCardBackground()
            }
            ViewThatFits(in: .vertical) {
                ForEach(Self.textScales, id: \.self) { scale in
                    arrangedLayout(textScale: scale)
                }
            }
        }
        .frame(width: layout.pointSize.width, height: layout.pointSize.height)
        .clipped()
    }

    @ViewBuilder
    private func arrangedLayout(textScale: CGFloat) -> some View {
        switch (layout, model.usesPhotoLayout) {
        case (.story, false): storyLayout(textScale: textScale)
        case (.square, false): squareLayout(textScale: textScale)
        case (_, true): photoLayout(textScale: textScale)
        }
    }

    private func storyLayout(textScale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            nameRow(nameSize: 32, style: .app, marker: Pop.yellow, foreground: Pop.ink)
            mapCanvas(box: .triviaStory)
                .popCard(shadow: Pop.theme.opacity(0.35), shadowOffset: 5)
            topicCard(fontSize: 14.5, headingSize: 20, iconSize: 32, textScale: textScale)
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity)
    }

    private func squareLayout(textScale: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 12) {
                nameRow(nameSize: 24, style: .app, marker: Pop.yellow, foreground: Pop.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                mapCanvas(box: .triviaSquare)
                    .popCard(shadow: Pop.theme.opacity(0.35), shadowOffset: 3)
            }
            topicCard(fontSize: 11.5, headingSize: 15, iconSize: 24, textScale: textScale)
        }
        .padding(18)
        // 右下の角のアプリ名(`ShareCardCanvas`)に掛けない。
        .padding(.bottom, 22)
    }

    // MARK: - 写真あり(1.8.0 (10))

    /// 上にその街の形を大きく、その下に名前と話題の箱。本文が長いときは形が小さくなり、それでも収まらなければ本文の文字を小さくする。
    private func photoLayout(textScale: CGFloat) -> some View {
        ShareCardPhotoComposition(model: model, spacing: isStory ? 10 : 8, minimumPolygonHeight: isStory ? 90 : 56) {
            ShareCardPhotoShape(shape: model.shape, boxStyle: boxStyle)
        } box: {
            switch model.arrangement {
            case .standard:
                VStack(alignment: .leading, spacing: isStory ? 8 : 6) {
                    namePanel(nameSize: isStory ? 26 : 20, padding: isStory ? 12 : 8)
                    if isStory {
                        topicCard(fontSize: 13.5, headingSize: 18, iconSize: 28, textScale: textScale)
                    } else {
                        topicCard(fontSize: 11, headingSize: 14, iconSize: 22, textScale: textScale)
                    }
                }
            // 縦書き・線の地図は`ShareCardCanvas`が`ShareCardEditorialCardView`で描くので、ここには来ない。
            case .compact, .vertical, .lineMap:
                compactTopicCard(textScale: textScale)
            }
        }
    }

    /// 小さい箱: 話題の見出しと名前・都道府県を1行にし、本文は全文のまま、余白と行間を詰める。
    private func compactTopicCard(textScale: CGFloat) -> some View {
        let baseFontSize: CGFloat = isStory ? 12.5 : 10
        let headingSize: CGFloat = isStory ? 14 : 12
        let textColor = boxStyle.primary(isLegend ? Pop.onNight : Pop.ink)
        return VStack(alignment: .leading, spacing: baseFontSize * 0.45) {
            ShareCardBesideShape(shape: model.besideShape, boxStyle: boxStyle, side: isStory ? 40 : 32) {
                compactHeading(headingSize: headingSize, textColor: textColor)
            }
            topicText(fontSize: baseFontSize * textScale, color: textColor, lineSpacingRatio: 0.15)
            legendNote(fontSize: baseFontSize * 0.8)
        }
        .padding(isStory ? 10 : 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .shareCardBox(
            boxStyle,
            fill: (isLegend ? Pop.night : Color.white).opacity(0.93),
            shadow: isLegend ? Pop.legend.opacity(0.6) : Pop.yellow.opacity(0.8),
            cornerRadius: 12,
            shadowOffset: 3
        )
    }

    /// 小さい箱の見出し(話題・名前・都道府県)。ふだんは1行。
    ///
    /// 長いスポット名(30文字のカスタムなど)は「…」で切らない(1.8.1 (4))。1行に入らなければ字を少しずつ小さくし(70%まで)、
    /// それでも入らなければ、話題(スポット名)を1行目に折り返しで全文、名前と都道府県を2行目にする(箱が縦に伸びる)。
    private func compactHeading(headingSize: CGFloat, textColor: Color) -> some View {
        ViewThatFits(in: .horizontal) {
            ForEach(ShareCardTextFit.scales, id: \.self) { scale in
                compactHeadingLine(headingSize: headingSize * scale, textColor: textColor)
                    .lineLimit(1)
            }
            compactHeadingStacked(headingSize: headingSize * ShareCardTextFit.minimumScale, textColor: textColor)
        }
    }

    /// 話題・名前・都道府県を1行に並べたもの。
    private func compactHeadingLine(headingSize: CGFloat, textColor: Color) -> some View {
        HStack(alignment: .center, spacing: 6) {
            // カスタムのスポット名が空なら見出しとアイコンを出さない(1.8.0 (18))。
            if content.hasTitle {
                compactTopicIcon
                // 1行に並べるのは本来の幅で入るときだけ(`compactHeading`)。並びが話題を狭く割り当てて「…」にしないよう、本来の幅で描く。
                ShareCardHeading(content.title, size: headingSize, marker: boxStyle.marker(isLegend ? Pop.legend : iconFill), foreground: textColor)
                    .fixedSize(horizontal: true, vertical: false)
            }
            compactNameAndPrefecture(headingSize: headingSize, textColor: textColor)
        }
    }

    /// 1行に入らないとき。話題(スポット名)を折り返して全文、その下に名前と都道府県。
    private func compactHeadingStacked(headingSize: CGFloat, textColor: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            if content.hasTitle {
                HStack(alignment: .top, spacing: 6) {
                    compactTopicIcon
                    ShareCardHeading(content.title, size: headingSize, marker: boxStyle.marker(isLegend ? Pop.legend : iconFill), foreground: textColor)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            compactNameAndPrefecture(headingSize: headingSize, textColor: textColor)
                .lineLimit(1)
        }
    }

    private var compactTopicIcon: some View {
        ShareCardIconBadge(
            systemImage: systemImage,
            fill: isLegend ? Pop.legend : iconFill,
            foreground: isLegend ? .white : Pop.inkOnAccent,
            size: isStory ? 20 : 16,
            boxStyle: boxStyle
        )
    }

    /// 名前と、右端の都道府県。
    private func compactNameAndPrefecture(headingSize: CGFloat, textColor: Color) -> some View {
        HStack(alignment: .center, spacing: 6) {
            Text(content.municipalityName)
                .font(typeface.heading(size: headingSize))
                .tracking(typeface.headingTracking(size: headingSize))
                .foregroundStyle(textColor)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 4)
            Text(content.prefectureName)
                .font(typeface.label(size: headingSize * 0.68, weight: .heavy))
                .foregroundStyle(boxStyle.secondary(isLegend ? Pop.onNight.opacity(0.7) : Pop.muted))
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    // MARK: - 部品

    /// 写真の上に置く、都道府県と名前のパネル。名前の長さに合わせて幅を決め、写真をなるべく隠さない。
    private func namePanel(nameSize: CGFloat, padding: CGFloat) -> some View {
        nameRow(nameSize: nameSize, style: boxStyle, marker: boxStyle.marker(), foreground: boxStyle.primary())
            .padding(padding)
        // すりガラスは画像に書き出せないため、ほぼ白の半透明にする(初訪問のパネルと同じ)。
        .shareCardBox(boxStyle, fill: Color.white.opacity(0.9), shadow: Pop.theme.opacity(0.35), shadowOffset: 3)
    }

    /// 名前と、そのすぐ上の行の都道府県。形を添えるとき(「文章の横」の`ShareCardModel.besideShape`は中くらい、
    /// 位置の`boxShape`は小さく)は名前の左に置く。
    private func nameRow(nameSize: CGFloat, style: ShareCardBoxStyle, marker: Color, foreground: Color) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if let shape = model.besideShape {
                ShareCardBoxShape(shape: shape, boxStyle: style, side: nameSize * 2.2)
            } else if let shape = model.boxShape {
                ShareCardBoxShape(shape: shape, boxStyle: style, side: nameSize * 1.5)
            }
            VStack(alignment: .leading, spacing: 0) {
                // 名前のすぐ上の行に県名だけ(1.8.0 (19)で「· 訪問済み」をやめた)。
                if !content.prefectureName.isEmpty {
                    ShareCardSubheading(text: content.prefectureName, size: max(11, nameSize * 0.45), color: foreground)
                }
                ShareCardFittingText { scale in
                    ShareCardHeading(content.municipalityName, size: nameSize * scale, marker: marker, foreground: foreground)
                }
            }
        }
    }

    private func mapCanvas(box: ShareCardMapBox) -> some View {
        ShareMapCanvas(
            map: map, visitedCodes: highlightedCodes, box: box, backdrop: backdrop, outlineWidth: 1,
            placeholderSystemImage: "mappin.and.ellipse"
        )
    }

    private var isLegend: Bool {
        if case .legend = content.topic { return true }
        return false
    }

    private var systemImage: String {
        switch content.topic {
        case .highlights: "sparkles"
        case .legend: "moon.stars.fill"
        case .spot: "figure.walk"
        }
    }

    /// 話題のカード。`textScale`は本文(スポットなら行うことと説明)だけに掛ける。見出しは同じ大きさのまま。
    private func topicCard(fontSize baseFontSize: CGFloat, headingSize: CGFloat, iconSize: CGFloat, textScale: CGFloat) -> some View {
        let fontSize = baseFontSize * textScale
        let textColor = boxStyle.primary(isLegend ? Pop.onNight : Pop.ink)
        return VStack(alignment: .leading, spacing: baseFontSize * 0.7) {
            // カスタムのスポット名が空なら見出しの行を出さない(1.8.0 (18))。
            if content.hasTitle {
                HStack(spacing: 8) {
                    ShareCardIconBadge(
                        systemImage: systemImage,
                        fill: isLegend ? Pop.legend : iconFill,
                        foreground: isLegend ? .white : Pop.inkOnAccent,
                        size: iconSize,
                        boxStyle: boxStyle
                    )
                    ShareCardHeading(content.title, size: headingSize, marker: boxStyle.marker(isLegend ? Pop.legend : iconFill), foreground: textColor)
                }
            }
            topicText(fontSize: fontSize, color: textColor, lineSpacingRatio: 0.3)
            legendNote(fontSize: baseFontSize * 0.8)
        }
        .padding(baseFontSize * 1.1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .shareCardBox(
            boxStyle,
            // 写真の上では写真の色が少し透けるようにする。文字が読める濃さは残す。
            fill: (isLegend ? Pop.night : Color.white).opacity(model.usesPhotoLayout ? 0.93 : 1),
            shadow: isLegend ? Pop.legend.opacity(0.6) : Pop.yellow.opacity(0.8),
            shadowOffset: 4
        )
    }

    /// みどころは黄色、スポットは図鑑の見出しと同じ水色。
    private var iconFill: Color {
        if case .spot = content.topic { return Pop.themeSoft }
        return Pop.yellow
    }

    /// 話題の本文。省略しない。スポットは見出しがスポット名なので、本文は行うこと(太字)と説明(1.8.0 (13))。
    @ViewBuilder
    private func topicText(fontSize: CGFloat, color: Color, lineSpacingRatio: CGFloat) -> some View {
        switch content.topic {
        case .highlights(let text), .legend(let text):
            paragraph(text, fontSize: fontSize, color: color, lineSpacingRatio: lineSpacingRatio)
        case .spot(_, let action, let detail):
            if let action {
                Text(action)
                    .font(typeface.body(size: fontSize * 1.2, weight: .heavy))
                    .foregroundStyle(color)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let detail {
                paragraph(detail, fontSize: fontSize * 1.05, color: color, lineSpacingRatio: lineSpacingRatio)
            }
        }
    }

    /// 伝説や噂話なので、事実と受け取られないよう注記する。
    @ViewBuilder
    private func legendNote(fontSize: CGFloat) -> some View {
        if isLegend {
            Text("※諸説あり")
                .font(typeface.body(size: fontSize, weight: .bold))
                .foregroundStyle(boxStyle.secondary(Pop.onNight.opacity(0.7)))
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
    }

    /// 本文。省略せず、行数を制限しない(箱が伸びる)。大きさは`textScale`で決める。
    private func paragraph(_ text: String, fontSize: CGFloat, color: Color, lineSpacingRatio: CGFloat) -> some View {
        Text(text)
            .font(typeface.body(size: fontSize, weight: .medium))
            .foregroundStyle(color)
            .lineSpacing(fontSize * lineSpacingRatio)
            .fixedSize(horizontal: false, vertical: true)
    }
}

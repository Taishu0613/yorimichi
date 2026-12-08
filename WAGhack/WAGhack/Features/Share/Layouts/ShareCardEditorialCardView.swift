import SwiftUI
import UIKit

/// 写真・動画を敷いた「縦書き」「線の地図」のカード(1.8.0 (14))。どの種類のカードも同じ並び(`ShareCardEditorialContent`)で描く。
///
/// (13)の箱のカードが「ロック画面みたい」と言われたので、iOSの部品に見えるもの(角丸の箱・半透明の大きな形・左寄せの白い字の塊)を使わない。
/// - 文字は白。写真が明るくて読めない所のために軽い影だけを落とす(グラデーションや暗くする処理はしない)。
/// - 地図はくっきりした線画(`SilhouetteMapView.Style.lineArt`)をカード幅の約3分の1で添える(`lineMapSide`、1.8.0 (15)で約2倍に)。
///   ポリゴン「なし」なら添えない(`ShareCardModel.showsLineMap`)。
/// - 数字・日付・県名の小さな行は、明るい写真(石垣・空)の上でも読めるよう(14)の1.2倍にし、影を少し濃く広くした(1.8.0 (15))。
/// - 縦書き: 名前(と県名)を縦書きで右上に。タップ・ドラッグで動かすのはこの名前のまとまり。数字・日付は左下に小さく、
///   本文は下に角の丸くない白い紙の札で全文。
/// - 線の地図: 「県名(小)／名前(大)／数字・日付(小)」と、名前の左に線の地図。本文はその下に全文(白い字)、いちばん下に細い線1本
///   (ヘアライン。1.8.1 (4)で上から下に移した)。タップ・ドラッグで動かすのはこのまとまり全体。
/// 名前・小さな行・数字と日付は「…」で切らない(`ShareCardFittingText`、1.8.1 (4))。
/// 本文が長いときは、豆知識の箱のカードと同じく本文の文字を少しずつ小さくして全文を入れる(`TriviaShareCardView.textScales`)。
struct ShareCardEditorialCardView: View {
    let model: ShareCardModel
    let content: ShareCardEditorialContent

    @Environment(\.shareCardTypeface) private var typeface

    private var size: ShareCardSize { model.size }
    private var isStory: Bool { size == .story }

    var body: some View {
        ZStack {
            if let photo = model.photo {
                ShareCardPhotoBackground(photo: photo, size: size.pointSize)
            }
            ViewThatFits(in: .vertical) {
                ForEach(TriviaShareCardView.textScales, id: \.self) { scale in
                    switch model.arrangement {
                    case .vertical: verticalLayout(textScale: scale)
                    // 箱のレイアウトは`ShareCardCanvas`が種類ごとのカードで描くので、ここには線の地図だけが来る。
                    case .lineMap, .standard, .compact: lineMapLayout(textScale: scale)
                    }
                }
            }
        }
        .frame(width: size.pointSize.width, height: size.pointSize.height)
        .clipped()
    }

    // MARK: - 縦書き

    private func verticalLayout(textScale: CGFloat) -> some View {
        ZStack {
            ShareCardPhotoComposition(model: model) {
                EmptyView()
            } box: {
                verticalNameBlock
                    .frame(maxWidth: .infinity, alignment: Alignment(horizontal: model.position.placement.horizontalAlignment, vertical: .center))
            }
            VStack(alignment: .leading, spacing: isStory ? 12 : 8) {
                Spacer(minLength: 0)
                if let body = content.body {
                    paperSlip(body, fontSize: (isStory ? 13 : 10.5) * textScale)
                }
                // 豆知識のカードは数字・日付が無い(1.8.0 (19)で「訪問済み」をやめた)ので、空の行を作らない。
                if !content.infoItems.isEmpty {
                    infoLine
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(ShareCardInsets.photoContent(size))
        }
    }

    /// 名前(大)とその左の県名(小)を縦書きで並べ、その下に線の地図を小さく添える。
    private var verticalNameBlock: some View {
        let nameSize = verticalNameSize
        return VStack(alignment: .trailing, spacing: nameSize * 0.35) {
            HStack(alignment: .top, spacing: nameSize * 0.18) {
                if !content.subtitle.isEmpty {
                    let subtitleSize = max(isStory ? 14 : 13, nameSize * 0.36)
                    ShareCardVerticalText(text: content.subtitle, size: subtitleSize, font: verticalFont(size: subtitleSize, isName: false), typeface: typeface)
                        .padding(.top, nameSize * 0.1)
                }
                ShareCardVerticalText(text: content.name, size: nameSize, font: verticalFont(size: nameSize, isName: true), typeface: typeface)
            }
            if model.showsLineMap {
                lineMap(side: lineMapSide)
            }
        }
        .foregroundStyle(.white)
        .shareCardTextShadow()
    }

    /// 縦書きの名前の大きさ。長い名前でも、並べる範囲の高さの半分ほどに収める。
    private var verticalNameSize: CGFloat {
        let area = ShareCardInsets.photoContentArea(size)
        let maximum: CGFloat = isStory ? 56 : 40
        let count = CGFloat(max(content.name.count, 1))
        return min(maximum, area.height * 0.5 / (count * ShareCardVerticalText.step(for: typeface)))
    }

    /// 縦書きの書体。明朝は横に詰めない(縦に並べると詰めた字は細長く見えるため)。
    private func verticalFont(size: CGFloat, isName: Bool) -> Font {
        switch typeface {
        case .gothic: .system(size: size, weight: isName ? .heavy : .bold)
        case .mincho: .custom(isName ? "HiraMinProN-W6" : "HiraMinProN-W3", fixedSize: size)
        }
    }

    // MARK: - 線の地図

    private func lineMapLayout(textScale: CGFloat) -> some View {
        ShareCardPhotoComposition(model: model) {
            EmptyView()
        } box: {
            VStack(alignment: .leading, spacing: isStory ? 10 : 7) {
                HStack(alignment: .center, spacing: isStory ? 12 : 9) {
                    if model.showsLineMap {
                        lineMap(side: lineMapSide)
                    }
                    VStack(alignment: .leading, spacing: isStory ? 3 : 2) {
                        if !content.subtitle.isEmpty {
                            ShareCardFittingText { scale in
                                Text(content.subtitle)
                                    .font(typeface.body(size: (isStory ? 14.5 : 12) * scale, weight: .bold))
                                    .tracking((isStory ? 1.5 : 1) * scale)
                            }
                        }
                        // 長いスポット名(30文字のカスタムなど)も「…」で切らず、縮めてから折り返す(1.8.1 (4))。
                        ShareCardFittingText { scale in
                            let nameSize = (isStory ? 34 : 25) * scale
                            Text(content.name)
                                .font(typeface.heading(size: nameSize))
                                .tracking(typeface.headingTracking(size: nameSize))
                        }
                        // 線の地図を大きくした(1.8.0 (15))ので横幅が足りない。1行に詰めて字が小さくならないよう、数字・日付を1つずつ行にする。
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(content.infoItems, id: \.self) { item in
                                infoText(item)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                if let body = content.body {
                    bodyText(body, fontSize: (isStory ? 13 : 10.5) * textScale, color: .white)
                }
                // 細い線1本はまとまりのいちばん下に引く(1.8.1 (4)。(14)〜(3)は上。「線を下側に変更したい」との声から)。
                hairline
                    .padding(.top, isStory ? 2 : 1)
            }
            .foregroundStyle(.white)
            .shareCardTextShadow()
        }
    }

    // MARK: - 部品

    /// 線の地図のまとまりの下に引く、白い細い線(ヘアライン)。
    private var hairline: some View {
        Rectangle()
            .fill(Color.white)
            .frame(height: 0.75)
    }

    /// 線の地図を収める四方の大きさ。縦長はカード幅の35%、正方形は高さが足りないので28%((14)は縦長で84pt・70pt)。
    private var lineMapSide: CGFloat {
        size.pointSize.width * (isStory ? 0.35 : 0.28)
    }

    /// 線の地図。街のカードは県の線画の中でその街を塗り、地図のカードは訪れた所を塗る(`ShareCardModel.lineMapShape`)。
    private func lineMap(side: CGFloat) -> some View {
        let shape = model.lineMapShape
        let frame = ShareCardShapeView.frameSize(for: shape, side: side)
        return ShareCardShapeView(shape: shape, boxStyle: .whiteLine, lineArtColor: .white)
            .frame(width: frame.width, height: frame.height)
    }

    /// 縦書きの左下の数字・日付。字間をあけて1行に並べる。白い字に影。
    private var infoLine: some View {
        infoText(content.infoItems.joined(separator: "   "))
            .foregroundStyle(.white)
            .shareCardTextShadow()
    }

    /// 数字・日付の小さな字。
    private func infoText(_ text: String) -> some View {
        // 長い1行(縦書きの制覇率・数・日付の3つ)が入りきらないときは、縮めてから折り返す(「…」で切らない、1.8.1 (4))。
        ShareCardFittingText { scale in
            let fontSize: CGFloat = (isStory ? 14 : 11.5) * scale
            Text(text)
                .font(typeface.label(size: fontSize, weight: .bold))
                .tracking(fontSize * 0.14)
                .monospacedDigit()
        }
    }

    /// 縦書きの本文の札。角をほとんど丸めない(2pt)、ほぼ不透明の白い紙に黒い字。
    private func paperSlip(_ body: ShareCardEditorialContent.Body, fontSize: CGFloat) -> some View {
        bodyText(body, fontSize: fontSize, color: .black)
            .padding(fontSize * 1.1)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.96), in: RoundedRectangle(cornerRadius: 2, style: .continuous))
    }

    /// 本文。省略せず、行数を制限しない。
    private func bodyText(_ body: ShareCardEditorialContent.Body, fontSize: CGFloat, color: Color) -> some View {
        VStack(alignment: .leading, spacing: fontSize * 0.5) {
            if let heading = body.heading {
                Text(heading)
                    .font(typeface.body(size: fontSize * 0.85, weight: .heavy))
                    .tracking(fontSize * 0.12)
                    .opacity(0.75)
            }
            if let lead = body.lead {
                Text(lead)
                    .font(typeface.body(size: fontSize * 1.15, weight: .heavy))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let text = body.text {
                Text(text)
                    .font(typeface.body(size: fontSize, weight: .medium))
                    .lineSpacing(fontSize * 0.35)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if body.isLegend {
                Text("※諸説あり")
                    .font(typeface.body(size: fontSize * 0.8, weight: .bold))
                    .opacity(0.7)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .foregroundStyle(color)
    }
}

extension View {
    /// 写真の上の白い字に落とす影。写真は暗くせず、字の縁にだけ影を付ける。
    /// 1.8.0 (15)で、明るい所(石垣・空)の上の小さい字が読めるよう、(14)の1本(0.4・半径2)を、縁の濃い影と広い薄い影の2本にした。
    func shareCardTextShadow() -> some View {
        compositingGroup()
            .shadow(color: .black.opacity(0.5), radius: 1.2, y: 0.5)
            .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
    }
}

/// 縦書きの文字。SwiftUIの`Text`は縦組みできず、`ImageRenderer`はUIKitの部品を描けないので、1字ずつ縦に積む。
///
/// 長音・ダッシュ・波線は90度回し、かっこ・句読点は縦書き用の字に置き換え、小さい「ゃ」「っ」などは右上に寄せる。
/// 字の送りはゴシックは字の大きさのまま、明朝は少しあける(「明朝の縦書きは詰めずに字間を少しあける」)。
struct ShareCardVerticalText: View {
    let text: String
    let size: CGFloat
    let font: Font
    let typeface: ShareCardTypeface

    /// 1字の送り(字の大きさに対する割合)。
    static func step(for typeface: ShareCardTypeface) -> CGFloat {
        typeface == .mincho ? 1.12 : 1.02
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Array(text.enumerated()), id: \.offset) { _, character in
                glyph(character)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(text)
    }

    private func glyph(_ character: Character) -> some View {
        let isSpace = character.isWhitespace
        return Text(String(Self.verticalForm(of: character)))
            .font(font)
            .rotationEffect(.degrees(Self.rotates(character) ? 90 : 0))
            .offset(x: Self.isSmallKana(character) ? size * 0.12 : 0, y: Self.isSmallKana(character) ? -size * 0.12 : 0)
            .frame(width: size * 1.05, height: size * (isSpace ? 0.5 : Self.step(for: typeface)))
    }

    private static let rotatedCharacters: Set<Character> = ["ー", "－", "-", "‐", "—", "―", "〜", "~", "～", "…", "‥", "=", "＝"]
    private static let verticalForms: [Character: Character] = [
        "「": "﹁", "」": "﹂", "『": "﹃", "』": "﹄", "（": "︵", "）": "︶", "(": "︵", ")": "︶",
        "、": "︑", "。": "︒", "【": "︻", "】": "︼",
    ]
    private static let smallKana: Set<Character> = Set("ぁぃぅぇぉっゃゅょゎァィゥェォッャュョヮヵヶ")

    static func rotates(_ character: Character) -> Bool { rotatedCharacters.contains(character) }
    static func verticalForm(of character: Character) -> Character { verticalForms[character] ?? character }
    static func isSmallKana(_ character: Character) -> Bool { smallKana.contains(character) }
}

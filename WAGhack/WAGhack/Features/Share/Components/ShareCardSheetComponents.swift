import SwiftUI
import UIKit

/// シェア画面の共通の骨組み。プレビュー→選択肢→縦長/正方形→注意書き→シェアするボタンの順に並べる。
///
/// 地図・市区町村のシェア(`ShareCardSheet`)とバッジのシェアで同じ並びにして、どこから開いても迷わないようにする。
/// プレビューはふだん共有するのと同じ画像(`ShareCardRenderer`の結果)を縮めて出す(`ShareCardPreview`)。
/// 写真を敷いたカードはタップ・ドラッグで動かすので、同じViewを同じ外観で描くプレビュー(`ShareCardInteractivePreview`)を渡す。
/// 動画(1.8.0 (14))はシェアするボタンの代わりに書き出しのボタンを置き(`footer`)、サイズは縦長に決める(`isSizeLocked`)。
struct ShareCardSheetScaffold<Preview: View, Controls: View, Footer: View>: View {
    let navigationTitle: String
    let footnote: String
    let rendered: RenderedShareCard?
    @Binding var size: ShareCardSize
    /// プレビューの上で指を動かしている間はスクロールさせない(縦にドラッグすると、箱より先にスクロールが動くため)。
    var isScrollDisabled = false
    /// サイズを選べないとき(動画は縦長だけ)。
    var isSizeLocked = false
    @ViewBuilder let preview: () -> Preview
    @ViewBuilder let controls: () -> Controls
    /// いちばん下のボタン。ふだんはシェアするボタン(`ShareCardShareButton`)。
    @ViewBuilder let footer: () -> Footer

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    preview()
                    VStack(alignment: .leading, spacing: 14) {
                        controls()
                        ShareCardSizePicker(size: $size)
                            .disabled(isSizeLocked)
                    }
                    PopFootnote(footnote)
                    footer()
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollDisabled(isScrollDisabled)
            .background(Pop.paper.ignoresSafeArea())
            .navigationTitle(navigationTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("閉じる", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }
}

extension ShareCardSheetScaffold where Preview == ShareCardPreview, Footer == ShareCardShareButton {
    /// 共有する画像をそのまま縮めて見せるプレビュー(バッジのシェアなど)。
    init(
        navigationTitle: String, footnote: String, rendered: RenderedShareCard?, size: Binding<ShareCardSize>,
        @ViewBuilder controls: @escaping () -> Controls
    ) {
        self.init(
            navigationTitle: navigationTitle, footnote: footnote, rendered: rendered, size: size,
            preview: { ShareCardPreview(rendered: rendered, size: size.wrappedValue) }, controls: controls,
            footer: { ShareCardShareButton(rendered: rendered) }
        )
    }
}

/// 縦長・正方形を選ぶ(シェア画面のいちばん下、1.8.0 (11))。
struct ShareCardSizePicker: View {
    @Binding var size: ShareCardSize

    var body: some View {
        // 「形」はポリゴンの行の見出しに使うので、こちらは「サイズ」(1.8.0 (11))。
        ShareCardLabeledControl("サイズ") {
            Picker("サイズ", selection: $size) {
                ForEach(ShareCardSize.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// 共有する画像のプレビュー。縦長でも画面に収まるよう高さを抑え、形の違いは縦横比で見せる。
struct ShareCardPreview: View {
    let rendered: RenderedShareCard?
    let size: ShareCardSize
    var placeholder = "カードを準備しています"

    var body: some View {
        Group {
            if let rendered {
                image(rendered)
            } else {
                ProgressView(placeholder)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Pop.themeTint, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
        }
        .aspectRatio(size.pixelSize.width / size.pixelSize.height, contentMode: .fit)
        .frame(maxHeight: 440)
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.2), value: size)
    }

    private func image(_ rendered: RenderedShareCard) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return Image(uiImage: rendered.image)
            .resizable()
            .scaledToFit()
            .clipShape(shape)
            .overlay(shape.stroke(Pop.border, lineWidth: 1))
            .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            .accessibilityLabel("シェアする画像のプレビュー")
    }
}

/// 共有シートを開くボタン。画像ができるまでは押せない同じ形のボタンを置き、読み込み後にレイアウトが跳ねないようにする。
/// 共有シートは`ShareCardActivity`で開く(シェアし終えた回数を数えるため。`ShareLink`では終えたかが分からない)。
struct ShareCardShareButton: View {
    let rendered: RenderedShareCard?

    var body: some View {
        Button {
            if let rendered { ShareCardActivity.present(rendered) }
        } label: {
            Label("シェアする", systemImage: "square.and.arrow.up")
                .frame(maxWidth: .infinity)
        }
        .popPrimaryButton()
        .disabled(rendered == nil)
    }
}

/// シェア画面の選択肢に付ける見出し。見出しの下の行(`ShareCardSubRow`)の間も同じ間隔にそろえる(1.8.0 (15))。
struct ShareCardLabeledControl<Control: View>: View {
    let title: String
    @ViewBuilder let control: () -> Control

    init(_ title: String, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.control = control
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Pop.ink)
            control()
        }
    }
}

/// カードの見出しの下に添える、日付などの小さな文字。
struct ShareCardCaption: View {
    let text: String
    var size: CGFloat = 13

    var body: some View {
        Text(text)
            .font(.system(size: size, weight: .bold, design: .rounded))
            .foregroundStyle(Pop.muted)
            .lineLimit(1)
            .fixedSize()
    }
}

import PhotosUI
import SwiftUI

// シェア画面(`ShareCardSheet`)の選択肢。状態は持たず、シェア画面の状態をBindingで受け取って変えるだけ。

/// 県の制覇率・旅の写真(県)で、どの都道府県(と政令指定都市)にするかを選ぶ1行(1.8.0 (11))。
/// 訪れたものだけを制覇率の高い順に並べ、政令指定都市はメニューの下の区切りに入れる(行を増やさないため)。
struct ShareCardRegionPicker: View {
    let candidates: ShareScopeCandidates
    @Binding var selection: ShareScope
    /// 政令指定都市も選べるか(県の制覇率だけ。旅の写真の県は都道府県だけ)。
    let includesDesignatedCities: Bool

    var body: some View {
        HStack {
            Text(includesDesignatedCities && !candidates.designatedCities.isEmpty ? "都道府県・政令市" : "都道府県")
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Pop.ink)
            Spacer(minLength: 8)
            Picker("都道府県", selection: $selection) {
                Section {
                    ForEach(candidates.prefectures, id: \.code) { prefecture in
                        Text("\(prefecture.name)　\(prefecture.progress.percentageText)").tag(ShareScope.prefecture(code: prefecture.code))
                    }
                }
                if includesDesignatedCities, !candidates.designatedCities.isEmpty {
                    Section("政令指定都市") {
                        ForEach(candidates.designatedCities, id: \.code) { city in
                            Text("\(city.name)　\(city.progress.visited)/\(city.progress.total)区").tag(ShareScope.designatedCity(code: city.code))
                        }
                    }
                }
            }
            .pickerStyle(.menu)
            .tint(Pop.theme)
        }
    }
}

/// 小さなチップを1行に並べる選択肢(旅の写真の文章、1.8.0 (11))。セグメントより軽く見せ、「どれか1つ」を選ぶ。
struct ShareCardChips<Value: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
        ShareCardLabeledControl(title) {
            HStack(spacing: 6) {
                ForEach(options) { option in
                    let isSelected = option == selection
                    Button {
                        selection = option
                    } label: {
                        Text(label(option))
                            .font(.footnote.weight(.bold))
                            .lineLimit(1)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .foregroundStyle(isSelected ? Color.white : Pop.ink)
                            .background(isSelected ? Pop.theme : Pop.themeTint, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }
}

/// 初訪問のカードの箱に載せる情報(全国の踏破率・県内の踏破率・年月日、1.8.0 (12))。文章のチップのすぐ下に置く、見出しの無い小さな1行。
struct ShareCardInfoLinePicker: View {
    @Binding var selection: ShareCardInfoLine

    var body: some View {
        Picker("箱の中の情報", selection: $selection) {
            ForEach(ShareCardInfoLine.allCases) { Text($0.title).tag($0) }
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
    }
}

/// 「形」の行(1.8.0 (11))。ポリゴンを大きく・文章の横・なしから選び、ポリゴンがあるときだけ右端の小さな切り替えで
/// 「形だけ / 県(日本)の中の位置」を選ぶ。
struct ShareCardPolygonControls: View {
    @Binding var polygonStyle: ShareCardPolygonStyle
    @Binding var shapeMode: ShareCardShapeMode
    /// 位置の切り替えの見出し(「県の中の位置」「日本の中の位置」)。nilなら位置を選べない範囲(全国など)。
    let locationTitle: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("形")
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Pop.ink)
                Spacer(minLength: 8)
                if let locationTitle, polygonStyle != .none {
                    Toggle(isOn: Binding(get: { shapeMode == .location }, set: { shapeMode = $0 ? .location : .shapeOnly })) {
                        Text(locationTitle)
                            .font(.caption.weight(.bold))
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)
                    .tint(Pop.theme)
                }
            }
            Picker("形", selection: $polygonStyle) {
                ForEach(ShareCardPolygonStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// 「レイアウト」の行(1.8.0 (14)。(11)〜(13)は「箱」の行の中の大きさだった)。標準・小さい箱・縦書き・線の地図。
struct ShareCardArrangementControls: View {
    @Binding var arrangement: ShareCardArrangement

    var body: some View {
        ShareCardSegmentedControl(title: "レイアウト", selection: $arrangement, options: ShareCardArrangement.allCases, label: \.title)
    }
}

/// 「箱」の行(1.8.0 (11))。見た目(アプリの色・白の線・黒の線)を選び、その下に書体(ゴシック・明朝)と枠線(あり・なし)を
/// 小さなセグメントで横に並べる(1.8.0 (13)。行を増やしすぎないため)。箱を使うレイアウト(標準・小さい箱)のときだけ出す。
struct ShareCardBoxControls: View {
    @Binding var boxStyle: ShareCardBoxStyle
    @Binding var typeface: ShareCardTypeface
    @Binding var border: ShareCardBorder

    var body: some View {
        ShareCardLabeledControl("箱") {
            Picker("箱の見た目", selection: $boxStyle) {
                ForEach(ShareCardBoxStyle.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            HStack(spacing: 12) {
                ShareCardSmallSegment(title: "書体", selection: $typeface, options: ShareCardTypeface.allCases, label: \.title)
                ShareCardSmallSegment(title: "枠線", selection: $border, options: ShareCardBorder.allCases, label: \.title)
            }
        }
    }
}

/// 小さな見出しと小さなセグメントの組(箱の行の書体・枠線)。
struct ShareCardSmallSegment<Value: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(Pop.muted)
                .accessibilityHidden(true)
            Picker(title, selection: $selection) {
                ForEach(options) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
        }
    }
}

/// 見出しと右寄せのメニューの1行。都道府県・政令指定都市・載せるスポットを選ぶ。
struct ShareCardMenuPicker<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [(value: Value, label: String)]

    init(title: String, selection: Binding<Value>, options: [(Value, String)]) {
        self.title = title
        _selection = selection
        self.options = options.map { (value: $0.0, label: $0.1) }
    }

    var body: some View {
        HStack {
            Text(title)
                .font(.subheadline.weight(.heavy))
                .foregroundStyle(Pop.ink)
            Spacer(minLength: 8)
            Picker(title, selection: $selection) {
                ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
            }
            .pickerStyle(.menu)
            .tint(Pop.theme)
        }
    }
}

/// 項目が少ない選択肢のセグメント(塗り・カードの種類・レイアウト・箱の見た目)。
struct ShareCardSegmentedControl<Value: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
        ShareCardLabeledControl(title) {
            Picker(title, selection: $selection) {
                ForEach(options) { Text(label($0)).tag($0) }
            }
            .pickerStyle(.segmented)
        }
    }
}

/// 背景の写真・動画を選ぶ・外す。写真はどのカードでも全面の背景で、カードの印象を大きく変えるので、シェア画面のいちばん上に置く(1.8.0 (11))。
/// まだ無ければ「写真を選ぶ」「動画を選ぶ」を目立たせる。動画(1.8.0 (14))を選ぶと、カードは動画に重ねるステッカーになる。
/// 写真と動画はどちらか一方(選んだ方に置き換える。シェア画面が`photoItem`・`videoItem`の変化で片方を外す)。
struct ShareCardPhotoControls: View {
    @Binding var photoItem: PhotosPickerItem?
    @Binding var photo: UIImage?
    @Binding var videoItem: PhotosPickerItem?
    let hasVideo: Bool
    /// 動画を外す(一時ファイルの片付けはシェア画面が行う)。
    let onRemoveVideo: () -> Void
    /// 動画を読み込んでいる間。
    let isLoadingVideo: Bool
    /// 写真・動画を読み込めなかったときの案内。
    let errorMessage: String?

    var body: some View {
        ShareCardLabeledControl("背景") {
            HStack(spacing: 10) {
                if photo == nil && !hasVideo {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label("写真を選ぶ", systemImage: "photo")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Pop.theme)
                    PhotosPicker(selection: $videoItem, matching: .videos) {
                        Label("動画を選ぶ", systemImage: "video")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Pop.theme)
                } else {
                    PhotosPicker(selection: $photoItem, matching: .images) {
                        Label(photo == nil ? "写真にする" : "写真を変える", systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                    .tint(Pop.theme)
                    PhotosPicker(selection: $videoItem, matching: .videos) {
                        Label(hasVideo ? "動画を変える" : "動画にする", systemImage: "video")
                    }
                    .buttonStyle(.bordered)
                    .tint(Pop.theme)
                    Button("外す", systemImage: "xmark.circle") {
                        if hasVideo {
                            onRemoveVideo()
                        } else {
                            photoItem = nil
                            photo = nil
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(Pop.muted)
                }
            }
            // 選んだ後は3つ並ぶので、小さめにして1行に収める。
            .controlSize(photo == nil && !hasVideo ? .regular : .small)
            if isLoadingVideo {
                ProgressView("動画を読み込んでいます")
                    .font(.footnote)
            } else if photo == nil && !hasVideo {
                // 写真が無い間は、その範囲の本物の地図を薄く敷いて描いている。
                Text("写真を選ぶと写真が主役のカードに、動画を選ぶと動画に載せるステッカーになり、レイアウトや形を選べます(今は地図を敷いています)")
                    .font(.footnote)
                    .foregroundStyle(Pop.muted)
            }
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
            }
        }
    }
}

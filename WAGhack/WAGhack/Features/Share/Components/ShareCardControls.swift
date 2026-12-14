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

/// 見出し(「レイアウト」「ポリゴンについて」「テキストについて」)の下に並べる1行(1.8.0 (15))。小さな見出しの下に選択肢。
/// 「ポリゴンの表示」「テキスト内容」のような長い見出しでも選択肢を狭めないよう、見出しは選択肢の上に置く。
/// 行の間は`ShareCardLabeledControl`の間隔にそろえる。
struct ShareCardSubRow<Control: View>: View {
    let title: String
    @ViewBuilder let control: () -> Control

    init(_ title: String, @ViewBuilder control: @escaping () -> Control) {
        self.title = title
        self.control = control
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(Pop.muted)
                .lineLimit(1)
                // 選択肢(Picker)に同じ見出しを付けて読み上げるので、ここは読み上げない。
                .accessibilityHidden(true)
            control()
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// 小さなチップを1行に並べる選択肢(テキストの「文章」、1.8.0 (11))。セグメントより軽く見せ、「どれか1つ」を選ぶ。
struct ShareCardChips<Value: Hashable & Identifiable>: View {
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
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

/// 「レイアウト」(1.8.0 (14)。(15)から箱の見た目をこの下に小さく出す)。標準・小さい箱・縦書き・線の地図。
/// 箱の見た目(アプリの色・白の線・黒の線)は、箱を使うレイアウト(標準・小さい箱)のときだけ出す。
/// (13)〜(18)の枠線(あり・なし)は、(19)で消した(いつも「なし」、`ShareCardModel.effectiveBorder`)。
/// 並び(上下・左右・重ねる、1.8.0 (17))は、そのうえポリゴン「大きく」のときだけ(ほかはポリゴンと文字を並べないため)。
struct ShareCardArrangementControls: View {
    @Binding var arrangement: ShareCardArrangement
    @Binding var boxStyle: ShareCardBoxStyle
    @Binding var stacking: ShareCardStacking
    let showsStacking: Bool

    var body: some View {
        ShareCardLabeledControl("レイアウト") {
            ShareCardSegmentedPicker(title: "レイアウト", selection: $arrangement, options: ShareCardArrangement.allCases, label: \.title)
            if arrangement.usesBox {
                ShareCardSubRow("箱") {
                    ShareCardSegmentedPicker(title: "箱の見た目", selection: $boxStyle, options: ShareCardBoxStyle.allCases, label: \.title)
                        .controlSize(.small)
                }
                if showsStacking {
                    ShareCardSubRow("並び") {
                        ShareCardSegmentedPicker(title: "並び", selection: $stacking, options: ShareCardStacking.allCases, label: \.title)
                            .controlSize(.small)
                    }
                }
            }
        }
    }
}

/// 「ポリゴンについて」(1.8.0 (15)。(11)〜(14)は「形」の行と、その右端の「県の中の位置」の切り替え)。
/// - ポリゴンの表示(〜(14)の「形」): 大きく・文章の横・なし。縦書き・線の地図でも選べる(大きく・文章の横はそのレイアウトの決まった置き方)。
/// - ポリゴン内容(〜(14)の「県の中の位置」): 市区町村だけ・県の中の位置・都道府県だけ。街から開いた旅の写真だけ。
///   (17)から街のカードか県のカードかもこれで決める(都道府県だけ=県のカード)ので、表示が「なし」でも・写真が無くても出す。
///   (22)から、政令指定都市の区・東京23区では「市の中の位置」「23区内の位置」も出す(並びと名前は街ごと、`shapeModeOptions`)。
/// - 市区町村の線(1.8.0 (19)): 県の中の位置(と(22)からの市の中の位置)のとき、ほかの市区町村の線を描くか。
///   初期値オフ(外形と街の塗りとピンだけ)。
///   線が出るのは写真・動画の上の線画(大きく・縦書き・線の地図)だけなので、写真・動画を敷いたときだけ出す。
/// 出すものが無ければ見出しごと出さない。
struct ShareCardPolygonControls: View {
    @Binding var polygonStyle: ShareCardPolygonStyle
    @Binding var shapeMode: ShareCardShapeMode
    @Binding var showsMunicipalityLines: Bool
    /// 選べるポリゴン内容(`ShareMunicipalityTarget.shapeModeOptions`)。
    let shapeModeOptions: [ShareCardShapeMode]
    /// ポリゴン内容の名前(`ShareMunicipalityTarget.title(of:)`。23区は「23区内の位置」)。
    let shapeModeTitle: (ShareCardShapeMode) -> String
    /// ポリゴンの表示を出すか(写真・動画を敷いたときだけ)。
    let showsPolygonStyle: Bool
    /// ポリゴン内容を選べるか(`ShareCardChoice.canChoosePolygonContent`)。
    let canChoosePlace: Bool

    var body: some View {
        if showsPolygonStyle || canChoosePlace {
            ShareCardLabeledControl("ポリゴンについて") {
                rows
            }
        }
    }

    @ViewBuilder
    private var rows: some View {
        if showsPolygonStyle {
            ShareCardSubRow("ポリゴンの表示") {
                ShareCardSegmentedPicker(title: "ポリゴンの表示", selection: $polygonStyle, options: ShareCardPolygonStyle.allCases, label: \.title)
            }
        }
        if canChoosePlace {
            ShareCardSubRow("ポリゴン内容") {
                VStack(alignment: .leading, spacing: 6) {
                    ShareCardSegmentedPicker(title: "ポリゴン内容", selection: $shapeMode, options: shapeModeOptions, label: shapeModeTitle)
                    if showsPolygonStyle, shapeMode.showsPosition {
                        ShareCardSmallToggle(title: "市区町村の線", isOn: $showsMunicipalityLines)
                    }
                }
            }
        }
    }
}

/// 選択肢の下に添える小さなオン・オフ(「市区町村の線」「説明を表示」、1.8.0 (19))。行を増やしすぎないよう、小さな字と小さなスイッチにする。
struct ShareCardSmallToggle: View {
    let title: String
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            Text(title)
                .font(.footnote.weight(.bold))
                .foregroundStyle(Pop.ink)
        }
        .toggleStyle(.switch)
        .controlSize(.mini)
        .tint(Pop.theme)
    }
}

/// 見出しの無いセグメント(見出しは呼び出し側の`ShareCardLabeledControl`・`ShareCardSubRow`が付ける)。
struct ShareCardSegmentedPicker<Value: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(options) { Text(label($0)).tag($0) }
        }
        .pickerStyle(.segmented)
    }
}

/// 右寄せにしないメニュー(テキストの「スポット」で載せるスポットを選ぶ)。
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
        Picker(title, selection: $selection) {
            ForEach(options, id: \.value) { Text($0.label).tag($0.value) }
        }
        .pickerStyle(.menu)
        .tint(Pop.theme)
    }
}

/// 見出しの付いた、項目が少ない選択肢のセグメント(シェアするタイプ・塗り)。
struct ShareCardSegmentedControl<Value: Hashable & Identifiable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let label: (Value) -> String

    var body: some View {
        ShareCardLabeledControl(title) {
            ShareCardSegmentedPicker(title: title, selection: $selection, options: options, label: label)
        }
    }
}

/// 背景の写真・動画を選ぶ・外す。写真はどのカードでも全面の背景で、カードの印象を大きく変えるので、シェア画面のいちばん上に置く(1.8.0 (11))。
/// まだ無ければ「写真を選ぶ」「動画を選ぶ」を目立たせる。動画(1.8.0 (14))を選ぶと、カードは動画に重ねるステッカーになる。
///
/// 1.8.0 (25)から、写真ライブラリで4つまで(`ShareBackgroundSet.maximumCount`)選べ、選んだ順に並ぶ。
/// 「写真を選ぶ」はライブラリの写真と動画をどちらも出し(写真と動画を混ぜて選べる)、「動画を選ぶ」は動画だけを出す。
/// 選び直すと、選んだものに置き換える(前に選んだものは選んだ状態で開くので、足したり外したりもできる)。
struct ShareCardPhotoControls: View {
    @Binding var pickerItems: [PhotosPickerItem]
    let hasPhoto: Bool
    let hasVideo: Bool
    /// 写真・動画を全部外す(一時ファイルの片付けはシェア画面が行う)。
    let onRemove: () -> Void
    /// 動画を読み込んでいる間。
    let isLoadingVideo: Bool
    /// 写真・動画を読み込めなかったときの案内。
    let errorMessage: String?

    private var hasBackground: Bool { hasPhoto || hasVideo }

    var body: some View {
        ShareCardLabeledControl("背景") {
            HStack(spacing: 10) {
                if !hasBackground {
                    picker(matching: .any(of: [.images, .videos])) {
                        Label("写真を選ぶ", systemImage: "photo")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Pop.theme)
                    picker(matching: .videos) {
                        Label("動画を選ぶ", systemImage: "video")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Pop.theme)
                } else {
                    picker(matching: .any(of: [.images, .videos])) {
                        Label(hasPhoto ? "写真を変える" : "写真にする", systemImage: "photo")
                    }
                    .buttonStyle(.bordered)
                    .tint(Pop.theme)
                    picker(matching: .videos) {
                        Label(hasVideo ? "動画を変える" : "動画にする", systemImage: "video")
                    }
                    .buttonStyle(.bordered)
                    .tint(Pop.theme)
                    Button("外す", systemImage: "xmark.circle", action: onRemove)
                        .buttonStyle(.bordered)
                        .tint(Pop.muted)
                }
            }
            // 選んだ後は3つ並ぶので、小さめにして1行に収める。
            .controlSize(hasBackground ? .small : .regular)
            if isLoadingVideo {
                ProgressView("動画を読み込んでいます")
                    .font(.footnote)
            } else if !hasBackground {
                // 写真が無い間は、その範囲の本物の地図を薄く敷いて描いている。
                Text("写真を選ぶと写真が主役のカードに、動画を選ぶと動画に載せるステッカーになり、レイアウトや形を選べます。\(ShareBackgroundSet.maximumCount)つまで選ぶと、まとめて作れます(今は地図を敷いています)")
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

    /// 4つまで、選んだ順に選べる写真ライブラリ。
    private func picker(matching filter: PHPickerFilter, @ViewBuilder label: @Sendable () -> some View) -> some View {
        PhotosPicker(
            selection: $pickerItems, maxSelectionCount: ShareBackgroundSet.maximumCount, selectionBehavior: .ordered,
            matching: filter, label: label
        )
    }
}

/// スポットの「カスタム」(1.8.0 (18))で、スポット名と説明を書く2つの入力欄。どちらも30文字まで(`ShareCardCustomSpot.maxLength`)。
/// 入力欄の右に残りの文字数を出し、31文字目からは入らないようにする(貼り付けた長い文も30文字で切る)。
/// 空のときは例を薄く出す(プレースホルダー)。カードには例を載せない。
///
/// 1.8.0 (20)で作り直した。(19)では1文字ごとに(変換中の文字も)30文字で切って保存(`@AppStorage`)に書き戻し、
/// そのたびにシェア画面全体(地図の形・カードの画像)を描き直していたため、日本語を打つと固まって落ちた。今は次のようにする。
/// - 入力中の文字はこの画面の`@State`(`draftName`・`draftDetail`)に持つ。シェア画面は描き直さない。
/// - 打つ手が0.3秒止まったら、まとめて`name`・`detail`(シェア画面の保存)に書き、カードを1回だけ描き直す。
/// - 文字数は確定した文字だけを切る(`ShareCardLimitedTextField`)。
struct ShareCardCustomSpotFields: View {
    /// シェア画面が持つ保存(`@AppStorage`)。入力が落ち着いたときだけ書く。
    @Binding var name: String
    @Binding var detail: String
    /// 入力欄に出している文字(確定した分)。開いたときの値は保存から取る。
    @State private var draftName: String
    @State private var draftDetail: String

    /// 打つ手が止まってから保存とカードの描き直しまで待つ時間。
    private static let commitDelay: Duration = .milliseconds(300)

    init(name: Binding<String>, detail: Binding<String>) {
        _name = name
        _detail = detail
        _draftName = State(initialValue: name.wrappedValue)
        _draftDetail = State(initialValue: detail.wrappedValue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            field(title: "スポット名", placeholder: ShareCardCustomSpot.namePlaceholder, text: $draftName)
            field(title: "説明", placeholder: ShareCardCustomSpot.detailPlaceholder, text: $draftDetail)
        }
        .task(id: draftName) {
            guard await Self.waitForPause() else { return }
            commitDrafts()
        }
        .task(id: draftDetail) {
            guard await Self.waitForPause() else { return }
            commitDrafts()
        }
        // 0.3秒たつ前に「カスタム」をやめたり画面を閉じたりしても、最後に書いた文字を残す。
        .onDisappear(perform: commitDrafts)
        // 外から変わったとき(写真を2つ以上敷いて「1枚目に合わせる」を押したとき、1.8.1 (5))は、入力欄もその文字にする。
        // 自分で書いた文字が保存されたときは同じ値なので書かない。
        .onChange(of: name) {
            if draftName != name { draftName = name }
        }
        .onChange(of: detail) {
            if draftDetail != detail { draftDetail = detail }
        }
    }

    /// 入力が0.3秒止まるのを待つ。待つ間に次の文字が入ると`task(id:)`が取り消されるので、そのときはfalse(書かない)。
    private static func waitForPause() async -> Bool {
        do {
            try await Task.sleep(for: commitDelay)
            return true
        } catch {
            // 取り消されたのは次の入力が来たため。新しい入力の方の待ちが書くので、ここでは何もしない。
            return false
        }
    }

    /// 入力中の文字を保存に書く。同じ値なら書かない(シェア画面を描き直さないため)。
    private func commitDrafts() {
        if name != draftName { name = draftName }
        if detail != draftDetail { detail = draftDetail }
    }

    private func field(title: String, placeholder: String, text: Binding<String>) -> some View {
        HStack(spacing: 8) {
            ShareCardLimitedTextField(title: title, placeholder: placeholder, text: text)
            Text("\(ShareCardCustomSpot.remainingCount(of: text.wrappedValue))")
                .font(.caption.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(Pop.muted)
                .frame(minWidth: 20, alignment: .trailing)
                .accessibilityLabel("残り\(ShareCardCustomSpot.remainingCount(of: text.wrappedValue))文字")
        }
    }
}

/// 写真・動画を2つ以上敷いたときに、カスタムの入力欄の上に出す一言(1.8.1 (5))。今見ている写真のカスタムを書き換えることを示す。
///
/// 1枚目は2枚目以降に引き継がれ、2枚目以降は書き換えるまで1枚目と同じ。書き換えた写真は「1枚目に合わせる」で引き継ぎに戻せる。
struct ShareCardCustomSpotPageNote: View {
    /// 今見ている写真の番号(1から)。
    let pageNumber: Int
    /// 2枚目以降で、まだ書き換えていない(1枚目を引き継いでいる)か。
    let followsFirst: Bool
    let onFollowFirst: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Label(message, systemImage: "photo")
                .font(.caption.weight(.bold))
                .foregroundStyle(Pop.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Spacer(minLength: 0)
            if pageNumber > 1, !followsFirst {
                Button("1枚目に合わせる", action: onFollowFirst)
                    .font(.caption.weight(.bold))
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .tint(Pop.theme)
            }
        }
    }

    private var message: String {
        if pageNumber == 1 { return "1枚目：2枚目以降にも使われます" }
        return followsFirst ? "\(pageNumber)枚目：1枚目と同じ(書くとこの写真だけ)" : "\(pageNumber)枚目：この写真だけ"
    }
}

/// 確定した文字だけを30文字で切る入力欄(1.8.0 (20))。
///
/// SwiftUIの`TextField`では、変換中(未確定の文字がある間)かどうかが分からず、変換の途中で文字を切って書き戻すと変換が切れてしまう。
/// そのため`UITextField`を包み、`markedTextRange`がnil(確定済み)のときだけ切って`text`に渡す。
/// 変換中は`text`を変えず、入力欄の文字にも触れない(残りの文字数は確定したときに変わる)。
private struct ShareCardLimitedTextField: UIViewRepresentable {
    let title: String
    let placeholder: String
    @Binding var text: String

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.borderStyle = .roundedRect
        field.placeholder = placeholder
        field.accessibilityLabel = title
        field.font = .preferredFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.returnKeyType = .done
        field.text = text
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.editingChanged(_:)), for: .editingChanged)
        // 横は親の幅に合わせて伸び縮みさせる(文字の長さで幅を決めない)。
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.text = $text
        // 変換中は書き換えない(書き換えると変換が切れ、入力と更新が繰り返される)。同じ文字なら書かない(カーソルを動かさない)。
        guard field.markedTextRange == nil, field.text != text else { return }
        field.text = text
    }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        /// 文字が変わるたび(変換中の変化と確定も含む)に呼ばれる。確定しているときだけ30文字で切って渡す。
        @objc func editingChanged(_ field: UITextField) {
            let current = field.text ?? ""
            guard let confirmed = ShareCardCustomSpot.confirmedText(current, isComposing: field.markedTextRange != nil) else { return }
            if current != confirmed { field.text = confirmed }
            if text.wrappedValue != confirmed { text.wrappedValue = confirmed }
        }

        /// 入力を終えたときにも確かめる(変換したまま入力欄を離れた場合に、30文字を超えた分を落とすため)。
        func textFieldDidEndEditing(_ field: UITextField) {
            editingChanged(field)
        }

        /// 「完了」でキーボードを閉じる。
        func textFieldShouldReturn(_ field: UITextField) -> Bool {
            field.resignFirstResponder()
            return true
        }
    }
}

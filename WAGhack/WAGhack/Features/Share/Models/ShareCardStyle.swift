import SwiftUI
import UIKit

/// カードの中の箱(件数・話題・名前を載せる囲み)の見た目。
///
/// 1.8.0 (5)で足し、(7)(8)で「6つのレイアウト」「文字の色3種」に置き換えたが、(8)の写真を暗くするグラデーションが
/// 「アプリの画像感が強くなる」との声で、1.8.0 (9)でこの箱の3種に戻した。写真を隠さず、写真の明るさで白と黒を選び分けてもらう。
/// 最後に選んだものを覚えておく(`storageKey`)。値はUserDefaultsに残るので、`rawValue`は変えないこと。
nonisolated enum ShareCardBoxStyle: String, CaseIterable, Identifiable, Hashable {
    /// 白い箱にテーマ色の枠とずらした影。
    case app
    /// 背景は透明で、白の枠と白の文字。どんな写真でも読めるよう、薄い影を落とす。
    case whiteLine
    /// 背景は透明で、黒の枠と黒の文字。明るい写真向け。
    case blackLine

    var id: Self { self }

    var title: String {
        switch self {
        case .app: "アプリの色"
        case .whiteLine: "白の線"
        case .blackLine: "黒の線"
        }
    }

    /// 最後に選んだ見た目を覚えておくキー(`@AppStorage`)。(5)(6)と同じキーにして、前に選んだ見た目を引き継ぐ。
    static let storageKey = "shareCardBoxStyle"
    /// 初めてシェアするときの見た目。
    static let defaultStyle: ShareCardBoxStyle = .app

    // 選択値はどこでも扱えるようにし、Popの配色を参照する処理だけを描画側に合わせる。
    /// 箱の中の主な文字の色。`app`のときは呼び出し側の色(ふだんは`Pop.ink`)。
    @MainActor
    func primary(_ appColor: Color = Pop.ink) -> Color {
        switch self {
        case .app: appColor
        case .whiteLine: .white
        case .blackLine: .black
        }
    }

    /// 箱の中の小さな見出し・単位の色。
    @MainActor
    func secondary(_ appColor: Color = Pop.muted) -> Color {
        switch self {
        case .app: appColor
        case .whiteLine: .white.opacity(0.85)
        case .blackLine: .black.opacity(0.7)
        }
    }

    /// 見出しの蛍光ペン。線の版は箱を透明にするので、塗りの帯も引かない(白い字に黄色の帯は読めないため)。
    @MainActor
    func marker(_ appColor: Color = Pop.yellow) -> Color {
        self == .app ? appColor : .clear
    }

    /// 踏破率のバーの塗りと地。
    @MainActor
    var progressFill: Color { primary(Pop.theme) }
    @MainActor
    var progressTrack: Color {
        switch self {
        case .app: Pop.themeTint.opacity(0.8)
        case .whiteLine: .white.opacity(0.3)
        case .blackLine: .black.opacity(0.15)
        }
    }

    /// 箱の見た目に合わせた形の描き方。白の線は写真の上の白い線、黒の線は明るい写真の上の黒い線。
    var silhouetteStyle: SilhouetteMapView.Style {
        switch self {
        case .app: .solid
        case .whiteLine: .overPhoto
        case .blackLine: .overLightPhoto
        }
    }

    /// 「県の中の位置」「日本の中の位置」で、塗らない区画を薄く塗る色。
    var locationContext: Color {
        switch self {
        case .app: .gray
        case .whiteLine: .white
        case .blackLine: .black
        }
    }
}

/// 写真(動画)を敷いたカードのレイアウト(1.8.0 (10)で標準・小さい箱、(14)で縦書き・線の地図を足した)。最後に選んだものを覚えておく。
///
/// (13)の箱のカードが「ロック画面みたい」(大きな半透明の形＝時計、左寄せの白い字と数字＝ウィジェット、角丸の枠＝iOSの部品)
/// との声から、箱を使わない2つを足した。どちらも文字は白で、写真が明るくて読めない所のために軽い影だけを落とす。
/// - 縦書き: 名前を縦書きで大きく右上に(タップ・ドラッグで動かせる)、県名はその左に小さく縦書き、その下に線の地図。
///   数字・日付は左下に小さく字間をあけて横書き、本文は下の白い紙の札に全文。
/// - 線の地図: 細い線1本で区切り、その下に「県名(小)／名前(大)／数字・日付(小)」と、名前の左に線の地図。本文は名前の下に全文。
/// どこに寄せるかはプレビューのタップ・ドラッグで決める(`ShareCardPosition`)。
/// 値はUserDefaultsに残るので`rawValue`は変えない(標準・小さい箱は(10)の「箱の大きさ」と同じキー・値)。
nonisolated enum ShareCardArrangement: String, CaseIterable, Identifiable, Hashable {
    /// (9)の箱を少し詰めたもの。載せる中身は(9)と同じ。
    case standard
    /// 箱をぐっと小さくして形を主役にする。中身は減らさず、並べ方と文字の大きさで詰める
    /// (制覇率の達成の札と「あと何市区町村で」だけは載せない、という声に合わせて省く)。
    case compact
    /// 縦書きの名前(1.8.0 (14))。
    case vertical
    /// 線の地図と横書きの名前(1.8.0 (14))。
    case lineMap

    var id: Self { self }

    var title: String {
        switch self {
        case .standard: "標準"
        case .compact: "小さい箱"
        case .vertical: "縦書き"
        case .lineMap: "線の地図"
        }
    }

    /// 箱(角丸の囲み)を使うレイアウトか。箱を使わない縦書き・線の地図は、箱の見た目・枠線を使わない
    /// (文字はいつも白、地図はいつも線の地図で、並びもレイアウトが決める。ポリゴンは「なし」だけが効く、1.8.0 (15))。
    var usesBox: Bool {
        switch self {
        case .standard, .compact: true
        case .vertical, .lineMap: false
        }
    }

    /// 初めに寄せる位置。縦書きは名前を右上に置く。
    var defaultPlacement: ShareCardPlacement {
        self == .vertical ? .topTrailing : .defaultPlacement
    }

    /// (13)までの「箱の大きさ」と同じキー(前に選んだ標準・小さい箱を引き継ぐ)。
    static let storageKey = "shareCardBoxSize"
    static let defaultArrangement: ShareCardArrangement = .standard
}

/// 写真を敷いたカードのポリゴン(1.8.0 (11))。シェア画面の「ポリゴンについて」の「ポリゴンの表示」で選び、最後に選んだものを覚えておく。
///
/// 縦書き・線の地図(1.8.0 (15)から)では、大きく・文章の横はそのレイアウトの決まった所に線の地図を添え、なしなら添えない。
/// 値はUserDefaultsに残るので`rawValue`は変えない。
nonisolated enum ShareCardPolygonStyle: String, CaseIterable, Identifiable, Hashable {
    /// 上に大きなポリゴン、その下に箱((10)までの並び)。ピンチで大きさを変えられる。
    case large
    /// 箱の中の名前・見出しの左に中くらいで添える。
    case beside
    /// 出さない(箱だけ)。
    case none

    var id: Self { self }

    var title: String {
        switch self {
        case .large: "大きく"
        case .beside: "文章の横"
        case .none: "なし"
        }
    }

    static let storageKey = "shareCardPolygonStyle"
    static let defaultStyle: ShareCardPolygonStyle = .large
}

/// 写真を敷いたカードで、ポリゴン「大きく」のときのポリゴンとテキスト(箱)の並び(1.8.0 (17))。
/// シェア画面の「レイアウト」の下の「並び」で選び、最後に選んだものを覚えておく。値はUserDefaultsに残るので`rawValue`は変えない。
/// 「ポリゴンとテキストの位置をもうちょっとレイアウトでバリエーションほしい」との声から、ボタンを増やしすぎない3つにした。
/// 縦書き・線の地図はレイアウトが並びを決めるので使わない。
nonisolated enum ShareCardStacking: String, CaseIterable, Identifiable, Hashable {
    /// 上に形・下に文字((16)までの並び)。
    case stacked
    /// 左に形・右に文字。
    case sideBySide
    /// 文字の下に形を大きく敷く(形は背景寄りに、カードの真ん中に大きく)。
    case overlaid

    var id: Self { self }

    var title: String {
        switch self {
        case .stacked: "上下"
        case .sideBySide: "左右"
        case .overlaid: "重ねる"
        }
    }

    static let storageKey = "shareCardStacking"
    static let defaultStacking: ShareCardStacking = .stacked
}

/// 「ポリゴン内容」(1.8.0 (8)で「県の中の位置」を足し、(15)で3択にした)。シェア画面の「ポリゴンについて」の「ポリゴン内容」で選び、最後に選んだものを覚えておく。
///
/// 「その街が何県のどこか分かるように」との声から「県の中の位置」を足し、(15)で「都道府県そのもの(市区町村分けなし)も選びたい」との声から
/// 「都道府県だけ」を足した。選べるのは街から開いた旅の写真だけ(`ShareCardChoice.canChoosePolygonContent`)。
/// (17)から、都道府県だけを選ぶと県のカードになる(`ShareTripPlace`。(18)から地図はその県の外形だけ)。
/// 県・全国の制覇率のカードはもともと塗った地図なので選ばせない(写真が無いカードだけ、(6)の見た目のまま見出しに日本の中の位置を添える)。
/// (22)で、政令指定都市の区・東京23区だけに「市の中の位置」「23区内の位置」(`cityLocation`)を足した。並びは狭い範囲から広い範囲へ。
/// 選べるかと名前は街によって変わるので、シェア画面は`ShareMunicipalityTarget.shapeModeOptions`・`title(of:)`を使う。
/// 値はUserDefaultsに残るので`rawValue`は変えない(`shapeOnly`・`location`は(8)からの値)。
nonisolated enum ShareCardShapeMode: String, CaseIterable, Identifiable, Hashable {
    /// その市区町村の形だけ。
    case shapeOnly
    /// その区のある市(23区)の形の中でその区を塗り、ピンを立てる(1.8.0 (22))。政令指定都市の区・東京23区だけ。
    /// ほかの区の線は「市区町村の線」のときだけ描く(県の中の位置と同じ)。
    case cityLocation
    /// 県の形の中でその市区町村を塗り、ピンを立てる。ほかの市区町村の線は「市区町村の線」のときだけ描く(1.8.0 (19))。
    case location
    /// 県の外形だけ(中の市区町村の線は描かない)。塗りは県全体(1.8.0 (15))。
    case prefectureOnly

    var id: Self { self }

    var title: String {
        switch self {
        case .shapeOnly: "市区町村だけ"
        case .cityLocation: "市の中の位置"
        case .location: "県の中の位置"
        case .prefectureOnly: "都道府県だけ"
        }
    }

    /// その街より広い範囲の地図(県の地図、市の中の位置なら市・23区の地図)を使うか。
    var usesSurroundingMap: Bool { self != .shapeOnly }

    /// 一回り広い範囲の中でその街を塗ってピンを立てる形か。「市区町村の線」を選べる(1.8.0 (19)、(22)から市の中の位置も)。
    var showsPosition: Bool { self == .location || self == .cityLocation }

    static let storageKey = "shareCardShapeMode"
    static let defaultMode: ShareCardShapeMode = .location

    /// 「県の中の位置」で、ほかの市区町村の線を描くか(シェア画面の「市区町村の線」、1.8.0 (19))を覚えておくキー。初めはオフ
    /// (県の外形と、その街の塗りとピンだけ)。値はUserDefaultsに残るので、キーは変えないこと。
    static let showsMunicipalityLinesStorageKey = "shareCardShowsMunicipalityLines"
}

/// 写真を敷いたカードの書体(1.8.0 (13))。シェア画面の「テキストについて」の「書体」で選び((13)(14)は「箱」の行の下)、最後に選んだものを覚えておく。
///
/// 明朝は、太い明朝を横に詰めた映画のタイトルのような見出しにする。外部の書体は同梱せず(使用許諾の問題を避けるため)、
/// iOSに入っているヒラギノ明朝だけを使う。見出し(市区町村名・スポット名・大きな数字・アプリ名)だけを横に詰め、本文は詰めない。
/// 写真が無いカードは(6)の見た目のまま、ゴシックで描く(`ShareCardModel.effectiveTypeface`)。値はUserDefaultsに残るので`rawValue`は変えない。
nonisolated enum ShareCardTypeface: String, CaseIterable, Identifiable, Hashable {
    /// アプリのふだんの書体(システムのゴシック)。(12)までの見た目。
    case gothic
    /// 太い明朝を横に詰めた見出しと、読みやすい明朝の本文。
    case mincho

    var id: Self { self }

    var title: String {
        switch self {
        case .gothic: "ゴシック"
        case .mincho: "明朝"
        }
    }

    static let storageKey = "shareCardTypeface"
    static let defaultTypeface: ShareCardTypeface = .gothic

    /// 明朝の見出しを横に詰める倍率。0.8〜0.85倍の間で、詰めても字がつぶれない値にした。
    static let condensedWidthRatio: CGFloat = 0.82
    /// 明朝の見出しの字間(文字の大きさに対する割合)。横に詰めたうえで、さらに少し寄せる。
    static let headingTrackingRatio: CGFloat = -0.04

    /// 見出し(市区町村名・スポット名・アプリ名)。
    func heading(size: CGFloat, weight: Font.Weight = .black) -> Font {
        switch self {
        case .gothic: .system(size: size, weight: weight)
        case .mincho: Self.condensedMincho(size: size)
        }
    }

    /// 大きな数字(踏破率・件数・年月日)。ゴシックは数字を丸ゴシックにする((12)まで同じ)。
    func number(size: CGFloat, weight: Font.Weight) -> Font {
        switch self {
        case .gothic: .system(size: size, weight: weight, design: .rounded)
        case .mincho: Self.condensedMincho(size: size)
        }
    }

    /// 本文・小さな見出し。明朝でも横に詰めない(読みやすさを優先する)。中太(medium)以上ならW6、それ以外はW3。
    /// 本文(medium)もW6にするのは、W3の白い細い字が写真の上で読みにくかったため。
    func body(size: CGFloat, weight: Font.Weight) -> Font {
        switch self {
        case .gothic: .system(size: size, weight: weight)
        case .mincho: .custom(Self.isBold(weight) ? "HiraMinProN-W6" : "HiraMinProN-W3", fixedSize: size)
        }
    }

    /// 数字の混じった小さな1行(小さい箱の記録・日付の脇など)。ゴシックは丸ゴシック、明朝は本文と同じく詰めない。
    func label(size: CGFloat, weight: Font.Weight) -> Font {
        switch self {
        case .gothic: .system(size: size, weight: weight, design: .rounded)
        case .mincho: body(size: size, weight: weight)
        }
    }

    /// 見出しの字間。ゴシックは詰めない。
    func headingTracking(size: CGFloat) -> CGFloat {
        self == .mincho ? size * Self.headingTrackingRatio : 0
    }

    private static func isBold(_ weight: Font.Weight) -> Bool {
        [Font.Weight.medium, .semibold, .bold, .heavy, .black].contains(weight)
    }

    /// 横に詰めたヒラギノ明朝W6。字の形の行列で横だけを縮めるので、文字の幅(並べたときの幅)も縮む。
    private static func condensedMincho(size: CGFloat) -> Font {
        let descriptor = UIFontDescriptor(name: "HiraMinProN-W6", size: size)
            .withMatrix(CGAffineTransform(scaleX: condensedWidthRatio, y: 1))
        return Font(UIFont(descriptor: descriptor, size: size) as CTFont)
    }
}

/// 箱の枠線(1.8.0 (13))。「なし」なら線を消す(アプリの色は塗りの箱のまま、白の線・黒の線は文字だけが写真の上に乗る)。
///
/// (13)〜(18)はシェア画面で選べたが、1.8.0 (19)で「なしをデフォルトに、設定から消して良い」との声から選択肢を消した。
/// 写真・動画を敷いたカードはいつも「なし」、写真が無いカードは(6)の見た目のまま「あり」で描く(`ShareCardModel.effectiveBorder`)。
/// (18)までに保存した「あり」(UserDefaultsの`shareCardBorder`)は読まない。
nonisolated enum ShareCardBorder: Hashable {
    case shown
    case hidden
}

extension EnvironmentValues {
    /// カードを描くときの書体と枠線。`ShareCardCanvas`がカードの見た目(`ShareCardModel`)から入れ、箱・見出し・アプリ名が読む。
    /// 箱(`shareCardBox`)は呼び出しが多いので、引数で配らずに環境で渡す(`.font`と同じ考え方)。
    @Entry var shareCardTypeface: ShareCardTypeface = .defaultTypeface
    @Entry var shareCardBorder: ShareCardBorder = .shown
}

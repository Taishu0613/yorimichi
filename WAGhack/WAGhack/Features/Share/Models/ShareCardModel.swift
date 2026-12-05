import UIKit

/// 1枚のカードを描くのに要るものすべて。
///
/// シェア画面(`ShareCardSheet`)が選んだ状態から作り、`ShareCardCanvas`が描き、`ShareCardRenderer.render(_:)`が画像にする。
/// 1.8.0 (9)で見た目を(6)の「箱」のカードに戻した。写真があれば全面に敷き(暗くしない)、上に大きな形(ポリゴン)、
/// その下に箱を置く(1.8.0 (10)。箱の大きさは`arrangement`)。(11)からポリゴンは「大きく / 文章の横 / なし」(`polygonStyle`)、
/// まとまりの位置はタップ・ドラッグで決める(`position`)。
/// 写真が無いときは(6)と同じ水玉の地に、本物の地図を薄く敷いた地図の枠を描く。
struct ShareCardModel {
    /// 写真を2つ以上敷いたときは、写真ごとのスポットの「カスタム」(1.8.1 (5))でページごとに差し替える(`ShareCardSheet.pageModel`)。
    var subject: ShareCardSubject
    var size: ShareCardSize
    /// カードに敷く写真。
    var photo: UIImage? = nil
    /// 動画に重ねるステッカーとして描くか(1.8.0 (14))。写真を敷いたときと同じ並びを、背景を透明にして描く(`usesPhotoLayout`)。
    var isVideoSticker = false
    /// 写真が無いときに地図の枠へ薄く敷く本物の地図。撮れるまで・撮れなかったときはnilで、図形だけの地図にする。
    var backdrop: ShareMapBackdrop? = nil
    var boxStyle: ShareCardBoxStyle = .defaultStyle
    /// 写真を敷いたときのレイアウト。写真が無いカードは並びが決まっているので使わない。
    var arrangement: ShareCardArrangement = .defaultArrangement
    /// 写真を敷いたときのポリゴン。写真が無いカードは並びが決まっているので使わない。
    var polygonStyle: ShareCardPolygonStyle = .defaultStyle
    /// 写真を敷いて、ポリゴン「大きく」のときのポリゴンとテキストの並び(1.8.0 (17))。
    var stacking: ShareCardStacking = .defaultStacking
    /// 写真を敷いたときの、まとまりの位置とポリゴンの大きさ。写真が無いカードでは使わない。
    var position: ShareCardPosition = .initial
    /// 「ポリゴン内容」で差し替える形(`ShareCardSubjectFactory.locationShape`)。街は県の中の位置か県の外形、県・政令市は日本の中の位置。
    /// nilなら「市区町村だけ」を選んだか、一回り大きな地図がまだ無い。
    var locationShape: ShareCardShape? = nil
    /// 写真を敷いたときの書体(1.8.0 (13))。写真が無いカードはゴシックで描く(`effectiveTypeface`)。
    var typeface: ShareCardTypeface = .defaultTypeface

    /// 実際に描く箱の見た目。白の線・黒の線は写真を隠さないための選択肢なので、写真が無いときはアプリの色で描く
    /// (水玉の地や薄い地図の上に白い字・線を載せると読めないため。(6)では写真が無くても線の版になっていた)。
    /// 箱を使わないレイアウト(縦書き・線の地図)は、文字がいつも白なので白の線として扱う(アプリ名も白い字で描くため)。
    var effectiveBoxStyle: ShareCardBoxStyle {
        guard usesPhotoLayout else { return .app }
        return usesEditorialLayout ? .whiteLine : boxStyle
    }

    /// 実際に描く書体。写真が無いカードは(6)の見た目のまま(箱の見た目と同じく、写真を敷いたときだけ選べる)。
    var effectiveTypeface: ShareCardTypeface { usesPhotoLayout ? typeface : .gothic }

    /// 箱とアプリ名の枠線。写真・動画を敷いたカードはいつも「なし」(1.8.0 (19)で選択肢を消した)、写真が無いカードは(6)の見た目のまま「あり」。
    var effectiveBorder: ShareCardBorder { usesPhotoLayout ? .hidden : .shown }

    /// 写真を敷いたときの並び(形・箱・位置を選べる)で描くか。写真を敷いたときと、動画のステッカーのとき。
    var usesPhotoLayout: Bool { photo != nil || isVideoSticker }

    /// 箱を使わない縦書き・線の地図で描くか(`ShareCardEditorialCardView`)。写真・動画を敷いたときだけ選べる。
    var usesEditorialLayout: Bool { usesPhotoLayout && !arrangement.usesBox }

    var summary: ShareCardSummary { subject.summary }
    /// 街のカード(初訪問・豆知識)で描くポリゴン。「県の中の位置」なら県の形の中でその街を塗り、「都道府県だけ」なら県の外形。
    var shape: ShareCardShape { locationShape ?? summary.shape }

    /// 写真を敷いて、ポリゴンを上に大きく描くか。
    var showsLargePolygon: Bool { usesPhotoLayout && arrangement.usesBox && polygonStyle == .large }

    /// 街のカードか(ポリゴンそのものが位置の形になる)。地図のカードはポリゴンがいつも塗った地図で、位置は見出しに小さく添える。
    private var isTownCard: Bool {
        switch subject {
        case .firstVisit, .trivia: true
        case .japan, .region: false
        }
    }

    /// 箱の中の名前・見出しの左に中くらいで添えるポリゴン(写真あり・「文章の横」、1.8.0 (11))。nilなら添えない。
    /// 街のカードは`shape`(位置を選べば県の中のその街)、地図のカードは塗った地図。
    var besideShape: ShareCardShape? {
        guard usesPhotoLayout, arrangement.usesBox, polygonStyle == .beside else { return nil }
        return isTownCard ? shape : summary.shape
    }

    /// 縦書き・線の地図に線の地図を添えるか。ポリゴン「なし」なら添えない(1.8.0 (15))。
    /// 大きく・文章の横は、どちらもそのレイアウトの決まった所に同じ大きさで添える。
    var showsLineMap: Bool { polygonStyle != .none }

    /// 縦書き・線の地図に添える線の地図。街のカードは「ポリゴン内容」で選んだ形(県の地図がまだ無ければその街の形)、
    /// 地図のカードは訪れた所を塗った県・日本の線画。
    var lineMapShape: ShareCardShape {
        isTownCard ? (locationShape ?? summary.shape) : summary.shape
    }

    /// 見出しに小さく添える、一回り大きな範囲の中の位置。nilなら添えない。
    ///
    /// - 写真なし: 「位置」を選んだときだけ添える((6)の見た目)。
    /// - 写真あり・大きく / 文章の横: 地図のカードは塗った地図をポリゴンにするので、位置は見出しの右に小さく添える。
    ///   街のカードはポリゴンそのものが位置の形になるので添えない(同じ形が2つ並ぶため)。
    /// - 写真あり・なし: 何も添えない。
    var boxShape: ShareCardShape? {
        guard usesPhotoLayout else { return locationShape }
        guard arrangement.usesBox, polygonStyle != .none, !isTownCard else { return nil }
        return locationShape
    }
}

/// カードの中身。
enum ShareCardSubject {
    /// 全国の地図。
    case japan(ShareCardContent, fill: ShareCardFill, maps: ShareCardMaps)
    /// 都道府県・政令指定都市・全国の都道府県の地図。地図を読み込めなかったときは`map`がnil。
    case region(RegionShareCardContent, map: SilhouetteMap?)
    /// 市区町村の初訪問。`highlightedCodes`は塗る区画(その街の全体)。
    case firstVisit(FirstVisitShareCardContent, map: SilhouetteMap?, highlightedCodes: Set<String>)
    /// 市区町村の豆知識(みどころ・都市伝説・この街でできること)。
    case trivia(TriviaShareCardContent, map: SilhouetteMap?, highlightedCodes: Set<String>)

    /// 画像と一緒に共有する文。
    var shareText: String {
        switch self {
        case .japan(let content, _, _): content.shareText
        case .region(let content, _): content.shareText
        case .firstVisit(let content, _, _): content.shareText
        case .trivia(let content, _, _): content.shareText
        }
    }

    /// 共有シートの上に出す見出し。「よりみち｜渋谷区」の短い形にする(1.8.1 (4))。
    /// (3)まではスポット名などを入れていて、長いと見出しが「…」で切れたため、場所の名前だけにした。
    var shareTitle: String {
        let place = switch self {
        case .japan: "わたしの日本地図"
        case .region(let content, _): content.name
        case .firstVisit(let content, _, _): content.municipalityName
        case .trivia(let content, _, _): content.municipalityName
        }
        return "よりみち｜\(place)"
    }
}

/// 共有するカード。画像と、一緒に共有する文・共有シートの見出し。
struct RenderedShareCard {
    let image: UIImage
    let message: String
    let title: String
}

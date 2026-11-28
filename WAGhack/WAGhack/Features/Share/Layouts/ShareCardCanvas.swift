import SwiftUI

/// カード1枚を描く。どのカードもここを通る(`ShareCardRenderer.render(_:)`)。
///
/// 1.8.0 (9)で、見た目を(6)の「箱」のカードに戻した。
/// - 写真があれば全面に敷く。写真は暗くしない(グラデーションは「アプリの画像感が強くなる」との声でやめた)。
/// - 写真の上は、ポリゴンと箱のまとまり(`ShareCardPhotoComposition`)。ポリゴンは大きく・文章の横・なし(`ShareCardPolygonStyle`)、
///   箱の大きさは2つ(`ShareCardBoxSize`)、まとまりはタップ・ドラッグで寄せる(`ShareCardPosition`、1.8.0 (11))。
/// - 箱の見た目は3種(`ShareCardBoxStyle`)。
/// - 書体(ゴシック・明朝)と箱の枠線(あり・なし)は環境(`shareCardTypeface`・`shareCardBorder`)で箱・見出し・アプリ名に渡す(1.8.0 (13))。
/// - アプリ名「よりみち」はカードの右下の角に小さく置き、箱と重なるときは右上、右上も重なるときは左下にする(`ShareCardLogoCorner`)。
///   写真の上では箱と同じ見た目(字の色・枠線・書体)にする。
struct ShareCardCanvas: View {
    let model: ShareCardModel

    var body: some View {
        content
            .overlayPreferenceValue(ShareCardBoxBoundsKey.self) { boxAnchor in
                GeometryReader { proxy in
                    let corner = ShareCardLogoCorner.corner(avoiding: boxAnchor.map { proxy[$0] }) {
                        ShareCardAppMark.cornerFrame($0, size: model.size)
                    }
                    ShareCardAppMark(
                        logoSize: ShareCardAppMark.logoSize(for: model.size), isOverPhoto: model.photo != nil, boxStyle: model.effectiveBoxStyle
                    )
                        .fixedSize()
                        .padding(ShareCardAppMark.margin(for: model.size))
                        .frame(width: proxy.size.width, height: proxy.size.height, alignment: corner.alignment)
                }
            }
            .coordinateSpace(.named(Self.coordinateSpace))
            .environment(\.shareCardTypeface, model.effectiveTypeface)
            .environment(\.shareCardBorder, model.effectiveBorder)
    }

    /// カードの座標(pt)。ポリゴンと箱のまとまりの枠(`ShareCardGroupFrameKey`)はこの座標で測る。
    static let coordinateSpace = "shareCard"

    @ViewBuilder
    private var content: some View {
        switch model.subject {
        case .japan(let content, let fill, let maps):
            JapanShareCardView(content: content, fill: fill, maps: maps, model: model)
        case .region(let content, let map):
            RegionShareCardView(content: content, map: map, model: model)
        case .firstVisit(let content, let map, let highlightedCodes):
            FirstVisitShareCardView(content: content, map: map, highlightedCodes: highlightedCodes, model: model)
        case .trivia(let content, let map, let highlightedCodes):
            TriviaShareCardView(content: content, map: map, highlightedCodes: highlightedCodes, model: model)
        }
    }
}

extension ShareCardSubject {
    /// 写真が無いときに本物の地図を敷く、地図の枠の種類。
    var mapBoxKind: ShareCardMapBoxKind {
        switch self {
        case .japan: .japan
        case .region: .region
        case .firstVisit: .firstVisit
        case .trivia: .trivia
        }
    }
}

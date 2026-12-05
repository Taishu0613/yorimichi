import CoreLocation
import MapKit
import SwiftUI

/// 地図を長押しして浮かせた区域。指を離すまで地図の上に重ねて描く(`MapLiftedAreaOverlay`)。
///
/// 浮かせたまま上へスワイプすると、その区域の詳細(市区町村ページなら市区町村、全国ページなら都道府県の一覧)を開く。
/// ピンを出していなくても、地図の区域から直接詳細へ行けるようにするための操作。
struct LiftedArea {
    /// 浮かせた区域の単位。指を離すまでにページが変わっても、浮かせた区域の単位で詳細を開く。
    nonisolated enum Kind: Equatable {
        /// 市区町村(政令指定都市の区を含む)。`area.code`は行政区域コード(5桁)。
        case municipality
        /// 政令指定都市まるごと。`area.code`は`DesignatedCity.key`(例: 「23/名古屋市」)。
        /// 東京23区まるごとも同じ扱いにする(`TokyoSpecialWards.key`、1.8.0 (29))。ただし上へ払うと、23区そのものの詳細は
        /// 持たないので東京都のページの「東京23区」の分類を開く(1.8.0 (31))。
        case designatedCity
        /// 都道府県(全国ページ、または市区町村ページで引いているとき(`AreaPressLevels`、1.8.0 (31)))。
        /// `area.code`は都道府県コード(2桁)。
        case prefecture
    }

    let area: PressedAreaName
    let kind: Kind
    let isVisited: Bool
    /// 区域の形を、浮かせた瞬間の地図のビューの座標(pt)に写したもの。浮かせている間は地図を動かさないので、作り直さない。
    let outline: Path
    /// 地図の上での塗り分け。浮かせた形も地図と同じ色で描く(`LiftedAreaLook`、1.8.0 (32))。
    let tone: LiftedAreaTone
    /// 長押しが成立した位置(地図のビューの座標)。
    let pressLocation: CGPoint
    /// 浮かせた瞬間の、ヘッダーやシートに隠れていない地図の範囲(地図のビューの座標)。浮かせた形はこの中央へ運ぶ。
    let visibleArea: CGRect
    /// 浮かせた形の長い方の辺を、少なくともこの長さ(pt)まで大きくする(`LiftedAreaPlacement`)。0なら大きくしない。
    /// 押し続けて上の段から降りてきた区域だけに使う(1.8.0 (31))。引いた地図で県から23区・区へ降りると、
    /// 区が数ptしかなく名前の吹き出しに隠れて見えなかったため、潜り込んだ先を読める大きさで見せる。
    var minimumSide: CGFloat = 0

    /// 押し続けて上の段から降りてきた区域を読める大きさで見せるときの、長い方の辺の長さ(pt)。
    static let steppedDownMinimumSide: CGFloat = 140
}

/// 浮かせた区域が地図の上でどう塗り分けられているか(1.8.0 (32))。
///
/// 浮かせた形は以前、どの区域も同じtealで描いていたが、地図の色(未訪問・訪問済み・23区の紫・政令指定都市の青・
/// 制覇の金色・都道府県の制覇率)のまま浮かせてほしいという指定があった。色そのもの(`LiftedAreaLook`)はSwiftUIの
/// 色なので地図の描き分け(`MunicipalityPuzzleLayer`)のスタイルから作り、ここでは区域の状態だけを持つ。
enum LiftedAreaTone: Equatable {
    /// 区・市区町村で、地図で下に敷いてある色(未訪問の区の下の薄い色)。
    enum Tint: Equatable {
        case none
        /// 訪れたことのある23区の中の、まだ訪れていない区(`TokyoSpecialWardsStyle.purpleFilledWardCodes`)。
        case tokyoSpecialWards
        /// 訪れたことのある政令指定都市の中の区(市の外周の中を薄い青で塗っている)。
        case designatedCity
    }

    case municipality(isVisited: Bool, tint: Tint)
    /// 政令指定都市まるごと・23区まるごと。`isCompleted`なら外周を金色にする。
    case city(isTokyoSpecialWards: Bool, isCompleted: Bool)
    case prefecture(PrefectureConquestLevel)

    /// 区・市区町村の地図での色を決める。訪れた区は下の色より訪問済みのtealを優先する(地図でも紫・青を重ねない・
    /// 重なっても訪問済みのtealが主に見えるため)。
    static func municipality(
        code: String, visitedCodes: Set<String>, visitedCityWardCodes: Set<String>
    ) -> LiftedAreaTone {
        let isVisited = visitedCodes.contains(code)
        let tint: Tint = if isVisited {
            .none
        } else if TokyoSpecialWardsStyle.purpleFilledWardCodes(visitedCodes: visitedCodes).contains(code) {
            .tokyoSpecialWards
        } else if visitedCityWardCodes.contains(code) {
            .designatedCity
        } else {
            .none
        }
        return .municipality(isVisited: isVisited, tint: tint)
    }
}

/// 浮かせた形を、隠れていない地図の範囲の上半分へ運ぶ置き方(1.8.0 (29)、上半分は1.8.0 (32))。
///
/// その場で浮かせるだけだと、形が押している指に隠れて見えなかった。はじめは地図の範囲の中央へ運んでいたが、
/// 中央も押している指と重なりやすかった(ユーザーの指摘)ため、範囲の上半分(`shapeArea`)の中央へ運ぶ。
/// 上半分の一番上は名前の吹き出しのために空けておき、吹き出しは形のすぐ上に置く(`MapLiftedAreaOverlay`)。
/// 大きな区域はその範囲に収まるまで縮める。小さな区域は拡大せず、浮かせた拡大率のままにする
/// (押し続けて上の段から降りてきた区域だけは、`minimumSide`まで大きくする。1.8.0 (31))。
nonisolated struct LiftedAreaPlacement: Equatable {
    /// 地図の範囲の縁から空ける余白(pt)。形が端に貼り付かないようにする。
    static let margin: CGFloat = 16
    /// 形の上に空けておく、名前の吹き出し(名前・案内・下の点)の高さ(pt)。
    static let calloutSpace: CGFloat = 64
    /// 見える範囲のうち、形を置いてよい上側の割合。指と重ならないよう上半分にする。値を変えればここだけで調整できる。
    static let upperFraction: CGFloat = 0.5

    /// 形にかける拡大率。地図のビューの左上を基準にかける。
    let scale: CGFloat
    /// 拡大した後に形をずらす量(pt)。
    let offset: CGSize

    /// 何も動かさない置き方(浮かせる前・下ろした後)。
    static let identity = LiftedAreaPlacement(scale: 1, offset: .zero)

    /// 浮かせた形を収める範囲。見える範囲の上半分から、縁の余白と上の吹き出しの分を除いたもの。
    static func shapeArea(in visibleArea: CGRect) -> CGRect {
        let upperHalf = CGRect(
            x: visibleArea.minX, y: visibleArea.minY,
            width: visibleArea.width, height: visibleArea.height * upperFraction
        )
        var area = upperHalf.insetBy(dx: margin, dy: margin)
        area.origin.y += calloutSpace
        area.size.height -= calloutSpace
        return area.standardized
    }

    /// 形を囲む範囲`outlineBounds`を、`raisedScale`倍(収まらなければ収まるまで縮めて)で`visibleArea`の上半分
    /// (`shapeArea`)の中央に置く。
    /// `minimumSide`を渡すと、長い方の辺がその長さ(pt)に届くまで大きくする(収める範囲に収まる大きさまで)。
    /// 形や範囲が空(レイアウト前など)なら、その場で`raisedScale`倍にするだけにする。
    static func centered(
        outlineBounds: CGRect, in visibleArea: CGRect, raisedScale: CGFloat, minimumSide: CGFloat = 0
    ) -> LiftedAreaPlacement {
        let available = shapeArea(in: visibleArea)
        guard !outlineBounds.isEmpty, !visibleArea.isEmpty, available.width > 0, available.height > 0 else {
            return around(CGPoint(x: outlineBounds.midX, y: outlineBounds.midY), scale: raisedScale, to: nil)
        }
        let fittingScale = min(available.width / outlineBounds.width, available.height / outlineBounds.height)
        let readableScale = minimumSide / max(outlineBounds.width, outlineBounds.height)
        let scale = min(max(raisedScale, readableScale), fittingScale)
        return around(
            CGPoint(x: outlineBounds.midX, y: outlineBounds.midY),
            scale: scale,
            to: CGPoint(x: available.midX, y: available.midY)
        )
    }

    /// `center`を`scale`倍した後、`target`(nilなら元の位置)へ来るようにする置き方。
    private static func around(_ center: CGPoint, scale: CGFloat, to target: CGPoint?) -> LiftedAreaPlacement {
        let destination = target ?? center
        return LiftedAreaPlacement(
            scale: scale,
            offset: CGSize(width: destination.x - center.x * scale, height: destination.y - center.y * scale)
        )
    }

    /// 地図のビューの座標の点が、この置き方でどこへ動くか。
    func apply(to point: CGPoint) -> CGPoint {
        CGPoint(x: point.x * scale + offset.width, y: point.y * scale + offset.height)
    }
}

/// 浮かせた区域を上へスワイプしたときの判定と、指に合わせて形を動かす量。
nonisolated enum MapAreaLiftSwipe {
    /// 詳細を開くのに必要な、上方向への移動量(pt)。指を少しずらしただけでは開かないよう、親指で軽く払う程度にする。
    static let openDistance: CGFloat = 60
    /// 形が指に付いていく割合。指より少し遅れて動かし、引っ張っている手応えを出す。
    private static let followRatio: CGFloat = 0.5
    /// 形を動かす上限(pt)。大きく払っても形が画面の上へ飛んでいかないようにする。
    private static let maximumLift: CGFloat = 80
    /// 下へ動かしたときに形が付いていく上限(pt)。下は開く方向ではないので、ほとんど動かさない。
    private static let maximumSink: CGFloat = 8

    /// 指を離した時点の移動量で、詳細を開くか。上へ`openDistance`以上、かつ横より縦に大きく動かしたときだけ開く
    /// (斜めや横に払ったときは、地図を見ていたい操作とみなして開かない)。
    static func opensDetail(after translation: CGSize) -> Bool {
        let upward = -translation.height
        return upward >= openDistance && upward > abs(translation.width)
    }

    /// 浮かせた形を縦に動かす量(pt、上が負)。
    static func liftOffset(for translation: CGSize) -> CGFloat {
        let offset = translation.height * followRatio
        return min(max(offset, -maximumLift), maximumSink)
    }
}

/// 「かくし技、みっけ！」のバッジ(1.8.1 (2)で段階式に)で、長押しの操作をどこまで見つけたか。
/// 訪問記録とは別に、端末のUserDefaultsに到達した段(0〜3)だけを持つ(`ShareCompletionCounter`と同じ持ち方)。
///
/// - 1(ブロンズ): 区域を長押しで浮かせた。
/// - 2(シルバー): 1回の長押しで、都道府県から押し続けて市区町村まで降りた。
/// - 3(ゴールド): 1回の長押しで、都道府県 → 政令指定都市(東京23区も同じ扱い) → 区と降りた。
///
/// 段は最高到達だけを保つので、いきなりゴールドに届いてもブロンズ・シルバーも同時に獲得する(順番は問わない)。
nonisolated enum HiddenGestureProgress {
    /// 値は`MapScreen`が`@AppStorage`で読み書きし、変わったらバッジを評価し直す。変えると今までの段が読めなくなる。
    static let storageKey = "map.hiddenGestureLevel"
    /// 1.8.1 (1)の数え方(長押し→上へ払って詳細を開いた回数)。1回以上あればブロンズとして引き継ぐ。
    /// 獲得の記録(`badges.ledger`)にも段1として残っているが、マスタの読み込み前で評価できなかった場合に備えて読む。
    static let legacyDetailOpenCountKey = "map.longPressDetailOpenCount"

    /// 1回の長押しで浮かせた段の並び(浮かせた順)から、その長押しで届いた段を求める。何も浮かせていなければ0。
    static func level(reaching liftedKinds: [LiftedArea.Kind]) -> Int {
        guard !liftedKinds.isEmpty else { return 0 }
        guard liftedKinds.first == .prefecture, liftedKinds.last == .municipality else { return 1 }
        return liftedKinds.contains(.designatedCity) ? 3 : 2
    }

    /// バッジの評価に渡す段。保存した段と、1.8.1 (1)で詳細を開いた回数(あればブロンズ)の大きい方。
    static func effectiveLevel(storedLevel: Int, legacyDetailOpenCount: Int) -> Int {
        max(storedLevel, legacyDetailOpenCount > 0 ? 1 : 0)
    }
}

/// 区域の形を、地図のビューの座標の`Path`にする。
nonisolated enum LiftedAreaOutline {
    /// 島ごとの外周と穴をそれぞれ閉じた線にする。穴(飛び地)を抜くため、塗るときは偶奇規則(`eoFill`)にすること。
    /// `project`で写せない点(地図の座標系に入らない点)は飛ばす。
    static func path(
        for polygons: [BoundaryPolygon], project: (CLLocationCoordinate2D) -> CGPoint?
    ) -> Path {
        var path = Path()
        for polygon in polygons {
            for ring in [polygon.exterior] + polygon.holes {
                let points = ring.compactMap(project)
                guard points.count >= 3 else { continue }
                path.addLines(points)
                path.closeSubpath()
            }
        }
        return path
    }
}

/// 浮かせる形から、遠く離れた島を除く(1.8.0 (30))。
///
/// 東京都をまるごと浮かせると、伊豆諸島・小笠原諸島まで入って形の範囲が南へ1,000km以上に伸び、画面に収めるために
/// 本土が小さな点になって読めなかった。浮かせるのは形を見せるためなので、本土(23区・多摩地域と東京湾の埋め立て地)だけにする。
/// 鹿児島県(奄美)・沖縄県(先島)・長崎県(対馬・五島)も離れた島を持つが、今回は変えていない(指定は東京都だけ)。
nonisolated enum LiftedAreaIslands {
    /// 東京都の本土とみなす島の北端の緯度の下限。伊豆諸島の北端の大島(約34.8度)より北、本土の南端(約35.5度)より南。
    static let tokyoMainlandMinimumLatitude = 35.2

    /// 浮かせる島。東京都(全国ページの都道府県)なら本土の島だけを返す。
    /// 離れた島そのものを長押ししたときは、その島が消えないよう全部の島を返す。
    static func polygonsToLift(
        of boundary: AdministrativeBoundary, as kind: LiftedArea.Kind, pressedAt coordinate: CLLocationCoordinate2D
    ) -> [BoundaryPolygon] {
        guard kind == .prefecture, boundary.code == TokyoSpecialWards.prefectureCode else { return boundary.polygons }
        let mainland = boundary.polygons.filter { $0.boundingBox.maxLatitude >= tokyoMainlandMinimumLatitude }
        guard !mainland.isEmpty, mainland.contains(where: { AreaHitTest.contains(coordinate, in: $0) }) else {
            return boundary.polygons
        }
        return mainland
    }
}

/// 市区町村ページで長押ししたとき、どの段から浮かせ、押し続けてどの段まで降りていくか(1.8.0 (31))。
///
/// 地図で見ている大きさの単位から始める。いくつもの県が見えるほど引いていれば都道府県から、
/// 市(23区)が画面に収まるくらいなら市(23区)まるごとから、寄っていれば市区町村から。
/// 押し続けると`DesignatedCityPressPolicy.narrowingDelay`ごとに一段ずつ降りる:
/// 都道府県 → 政令指定都市・東京23区(指がその中にあるときだけ) → 区・市区町村。
nonisolated enum AreaPressLevels {
    /// これより広い範囲(横幅)を見ていれば、都道府県から始める。横幅390ptの画面で、東京都の本土(東西約90km)が
    /// 画面の4分の3ほどになり、隣の県の端も見える縮尺。23区(約30km)は100pt足らずで、
    /// 23区から始めると県の中のどこを押したのか分かりにくい。
    /// 1.8.0 (31)〜(32)は150kmだったが、もう少し寄った縮尺から県で浮かせたいとの要望で120kmにした(1.8.0 (33))。
    static let prefectureFirstMinimumWidthMeters: Double = 120_000

    /// 浮かせる段を、押し始めに浮かせる順に並べる。最後は必ず市区町村(指の下の区域そのもの)。
    /// - Parameters:
    ///   - visibleWidthMeters: 今見ている範囲の横幅。分からなければ(レイアウト前など)nil。
    ///   - isInCity: 指の下が政令指定都市の区か東京23区の区か。
    ///   - cityFitsOnScreen: その市(23区)が今の表示範囲に収まっているか(`DesignatedCityPressPolicy.selectsWholeCity`)。
    static func levels(visibleWidthMeters: Double?, isInCity: Bool, cityFitsOnScreen: Bool) -> [LiftedArea.Kind] {
        if let visibleWidthMeters, visibleWidthMeters >= prefectureFirstMinimumWidthMeters {
            return isInCity ? [.prefecture, .designatedCity, .municipality] : [.prefecture, .municipality]
        }
        if isInCity, cityFitsOnScreen {
            return [.designatedCity, .municipality]
        }
        return [.municipality]
    }
}

/// 政令指定都市の区(と東京23区の区、1.8.0 (29))を長押ししたとき、市(23区)まるごとを浮かせるか、区を浮かせるか。
///
/// 地図で見ている大きさの単位を選ぶ(Appleマップで、引くと市・寄ると区の名前が出るのと同じ考え)。
/// 市まるごとを浮かせても、押し続ければ指の下の区に切り替わるので、引いたままでも区を選べる。
nonisolated enum DesignatedCityPressPolicy {
    /// 市まるごとを浮かせてから、押し続けて区に切り替わるまでの時間。都道府県から一段ずつ降りるときも同じ間隔(1.8.0 (31))。
    /// 0.6秒では市まるごとを見ている間に区へ切り替わってしまい短かったため、1.2秒にした(1.8.0 (29)、ユーザーの指摘)。
    static let narrowingDelay: Duration = .milliseconds(1_200)
    /// 押し続けているとみなす指のずれ(pt)。これより動かしたら上へ払う操作とみなし、区に切り替えない。
    static let holdingTolerance: CGFloat = 10

    /// 市の範囲が今の表示範囲に縦横とも収まっていれば、市まるごとを選ぶ。
    static func selectsWholeCity(cityRect: MKMapRect, visibleRect: MKMapRect) -> Bool {
        guard visibleRect.width > 0, visibleRect.height > 0 else { return false }
        return cityRect.width <= visibleRect.width && cityRect.height <= visibleRect.height
    }

    /// 指をほぼ動かさずに押し続けているか。
    static func isHoldingStill(_ translation: CGSize) -> Bool {
        hypot(translation.width, translation.height) <= holdingTolerance
    }

    /// 区域の島すべてを囲む範囲(地図の平面座標)。
    static func mapRect(of polygons: [BoundaryPolygon]) -> MKMapRect {
        polygons.reduce(MKMapRect.null) { rect, polygon in
            let box = polygon.boundingBox
            let northWest = MKMapPoint(CLLocationCoordinate2D(latitude: box.maxLatitude, longitude: box.minLongitude))
            let southEast = MKMapPoint(CLLocationCoordinate2D(latitude: box.minLatitude, longitude: box.maxLongitude))
            let boxRect = MKMapRect(
                x: northWest.x, y: northWest.y, width: southEast.x - northWest.x, height: southEast.y - northWest.y
            )
            return rect.union(boxRect)
        }
    }
}

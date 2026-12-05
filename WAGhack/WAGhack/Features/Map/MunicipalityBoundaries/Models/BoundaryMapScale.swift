import MapKit

/// 地図の縮尺(1ptあたりのm)。境界線の太さと、ヘッダーのページの自動切り替えの判断に使う。
nonisolated struct BoundaryMapScale: Equatable, Sendable {
    /// 画面の横幅(m)。
    let visibleWidthMeters: Double
    let metersPerPoint: Double

    /// カメラが止まったときの表示範囲(`MapCameraUpdateContext.rect`)と、その範囲を描く地図の横幅(pt)から求める。
    /// 横幅が0(レイアウト前)ならnil。
    init?(visibleRect: MKMapRect, mapWidthPoints: CGFloat) {
        guard mapWidthPoints > 0, visibleRect.width > 0 else { return nil }
        // 中心の緯度で換算する(メルカトル図法なので、同じ幅でも緯度によって実際の距離が変わる)。
        let centerLatitude = MKMapPoint(x: visibleRect.midX, y: visibleRect.midY).coordinate.latitude
        visibleWidthMeters = visibleRect.width / MKMapPointsPerMeterAtLatitude(centerLatitude)
        metersPerPoint = visibleWidthMeters / Double(mapWidthPoints)
    }
}

/// 境界線の太さ(pt)。拡大するほど太く、縮小するほど細くする。
///
/// MapKitの線の太さは画面上のptで固定され、縮尺に追従しない。全国表示に合わせた細さのままだと
/// 県・市区町村まで寄ったときに線が頼りなく、逆に寄ったときの太さのまま引くと小さな県や市区町村が
/// 線で塗りつぶされて潰れる。そこで縮尺の対数に比例して、両端の太さの間を補間する。
nonisolated struct BoundaryLineWidths: Equatable, Sendable {
    /// 県境・海岸線。塗られた都道府県の縁取りも同じ太さにする(下の灰色がはみ出して見えないように)。
    let prefectureBorder: CGFloat
    /// 市区町村のピースの線。
    let municipalityLine: CGFloat
    /// 現在地の市区町村の縁取り。県境の上に重なっても隠れないよう、常に県境より太くする。
    let currentOutline: CGFloat
    /// 訪れた政令指定都市・東京23区の外周(1.8.0 (27)で縮尺により主役を替える)。
    /// 引いた縮尺(`framesAreSubdued`がfalse)では区の線よりはっきり太く、県境よりわずかに細くして「市のまとまり」を主役にする。
    /// 区が見分けられるほど寄った縮尺では区の線と同じ太さに落とし、色も薄くして(`DesignatedCityStyle`)区を主役にする。
    let designatedCityOutline: CGFloat
    /// 区が主役の縮尺か。政令指定都市・23区の外周を控えめに描く(`designatedCityOutline`)。
    let framesAreSubdued: Bool

    /// これより引いた縮尺(全国〜地方)では、最も細い太さにする。
    /// 全国表示では小さな県や市区町村が線で潰れないよう、県境も1pt未満にしている。
    static let widestMetersPerPoint = 3_000.0
    /// これより寄った縮尺(市区町村全体が画面に収まる程度)では、最も太い太さにする。
    static let closestMetersPerPoint = 60.0
    /// 太さの段階数。カメラが止まるたびに少しずつ太さが変わると、そのたびに全ピースの描き直しが走るため、
    /// 段階に丸めて変化の回数を抑える。
    static let steps = 8.0
    /// 段の切り替えのヒステリシス(1段の幅に対する割合)。今の段の境目を、この割合だけ越えてから次の段へ移る。
    ///
    /// 段の境目は横幅390ptの画面で約130km・79km・49km・30kmに来る。130kmは網目(未訪問の市区町村)を出し入れする
    /// 120〜150kmの帯の中、49kmはLOD2↔3の切替(50/65km)とほぼ同じ縮尺で、境目付近を行き来するたびに
    /// 全ピースの描き直しが繰り返されていた。1段は縮尺の約1.6倍に当たり、0.25段は約13%の拡大・縮小になる。
    static let stepHysteresis = 0.25

    static let prefectureBorderRange: ClosedRange<CGFloat> = 0.8...3.2
    static let municipalityLineRange: ClosedRange<CGFloat> = 0.35...2.2
    static let currentOutlineRange: ClosedRange<CGFloat> = 1.8...3.8
    /// 政令指定都市・23区の外周を控えめにする段(この段以上)。横幅390ptの画面で約80km未満。
    /// 横浜市(約30km)が画面の半分ほどになり、区(数km)が数十ptで見分けられる縮尺。
    static let subduedFrameStep = 6
    /// 引いた縮尺での政令指定都市・23区の外周の太さ(県境に対する倍率)。県境と取り違えないよう、わずかに細くする。
    static let clearFrameRatio: CGFloat = 0.9

    /// 演出(`MapAreaEffectTimeline`)の線の太さを書いたときの基準。以前の固定値。
    private static let designedMunicipalityLine: CGFloat = 0.7
    private static let designedOutline: CGFloat = 2.5

    /// 最も引いた縮尺の太さ。縮尺がまだ分からない起動直後に使う(細い方が潰れる心配がない)。
    static let widest = BoundaryLineWidths(step: 0)

    /// 段階(0=最も引いた縮尺 〜 `steps`=最も寄った縮尺)。太さはこの値だけから決まる。
    let step: Int

    /// 縮尺から太さを決める(ヒステリシスなし)。
    init(scale: BoundaryMapScale) {
        self.init(step: Int(Self.stepPosition(metersPerPoint: scale.metersPerPoint).rounded()))
    }

    /// 今の太さ(`current`)と縮尺から、次の太さを決める。境目をわずかに越えただけなら今の段を保つ
    /// (`stepHysteresis`。`UnvisitedMunicipalityVisibility`・`BoundaryLODSelector`と同じ考え方)。
    init(scale: BoundaryMapScale, current: BoundaryLineWidths) {
        let position = Self.stepPosition(metersPerPoint: scale.metersPerPoint)
        if abs(position - Double(current.step)) <= 0.5 + Self.stepHysteresis {
            self = current
        } else {
            self.init(step: Int(position.rounded()))
        }
    }

    private init(step: Int) {
        self.step = step
        let closeness = Double(step) / Self.steps
        prefectureBorder = Self.interpolate(Self.prefectureBorderRange, closeness)
        municipalityLine = Self.interpolate(Self.municipalityLineRange, closeness)
        currentOutline = Self.interpolate(Self.currentOutlineRange, closeness)
        framesAreSubdued = step >= Self.subduedFrameStep
        designatedCityOutline = framesAreSubdued ? municipalityLine : prefectureBorder * Self.clearFrameRatio
    }

    /// 演出の市区町村の線を、今の縮尺に合わせて太らせる倍率。
    var pieceStrokeScale: Double {
        Double(municipalityLine / Self.designedMunicipalityLine)
    }

    /// 演出の縁取り(現在地・都道府県)を、今の縮尺に合わせて太らせる倍率。
    var outlineScale: Double {
        Double(currentOutline / Self.designedOutline)
    }

    /// 縮尺を0(引き)〜1(寄り)に換算し、`steps`段に丸める。
    static func closeness(metersPerPoint: Double) -> Double {
        stepPosition(metersPerPoint: metersPerPoint).rounded() / steps
    }

    /// 縮尺を0(引き)〜`steps`(寄り)の連続値に換算する。縮尺の対数に比例する。
    private static func stepPosition(metersPerPoint: Double) -> Double {
        guard metersPerPoint.isFinite, metersPerPoint > 0 else { return 0 }
        let clamped = min(max(metersPerPoint, closestMetersPerPoint), widestMetersPerPoint)
        let ratio = log(widestMetersPerPoint / clamped) / log(widestMetersPerPoint / closestMetersPerPoint)
        return ratio * steps
    }

    private static func interpolate(_ range: ClosedRange<CGFloat>, _ closeness: Double) -> CGFloat {
        range.lowerBound + (range.upperBound - range.lowerBound) * CGFloat(closeness)
    }
}

/// ユーザーが地図を拡大したときに、ヘッダーのページ(`MapProgressPage`)を市区町村へ切り替えるかの判断。
///
/// 都道府県ページのまま市区町村が見える縮尺まで寄ると、都道府県単位の塗りしか見えず「どこを回ったか」が分からない。
/// そこで、市区町村ページで区域へ寄せる縮尺(`BoundaryFocusRect`。多くの市区町村は数km〜数十km四方)の
/// 付近まで寄ったら、市区町村のパズル表示に切り替える。
nonisolated enum MapProgressPageZoomPolicy {
    /// 画面の横幅がこれ以下になったら市区町村ページにする。
    /// 都道府県ページで県全体へ寄せたとき(最も幅の狭い大阪府でも余白込みで60km前後)より十分狭くし、
    /// 県全体を見ている状態で切り替わらないようにしている。
    static let municipalityPageMaximumVisibleWidthMeters: CLLocationDistance = 40_000

    static func shouldSwitchToMunicipalities(visibleWidthMeters: CLLocationDistance) -> Bool {
        visibleWidthMeters <= municipalityPageMaximumVisibleWidthMeters
    }
}

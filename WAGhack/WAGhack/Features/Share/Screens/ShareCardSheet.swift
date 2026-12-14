import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import os

/// シェア画面をどこから開いたか。開いた場所で、上の切り替え(範囲)の選択肢が変わる。
enum ShareCardSheetEntry {
    /// 旅の記録・都道府県の画面・政令指定都市の画面・節目達成の知らせから。範囲は全国・都道府県・政令指定都市。
    case region(ShareScope)
    /// 市区町村(図鑑の各見出し・図鑑のツールバー・初訪問のお祝い)から。範囲は「この街 / その県 / 全国」。
    /// `initialKind`は押した入口の種類。出せない種類なら、出せる最初の種類で開く。
    case town(MunicipalityShareSubject, initialKind: MunicipalityShareKind?)
}

/// 地図・市区町村のカードをシェアする画面(1.8.0 (5)で地図のシェアと市区町村のシェアを1つにした)。
///
/// 1.8.0 (11)で、ボタンを増やさずに使いみちの順に並べ直し、(15)で「ポリゴンについて」「テキストについて」の見出しにまとめた(上から)。
/// 見出しの名前は(15)でユーザーが決めた(「シェアする内容」→「シェアするタイプ」、「形」→「ポリゴンの表示」、「文章」→「テキスト内容」)。
/// 1. 背景: 写真・動画を選ぶ・変える・外す。写真はカードの印象を大きく変えるのでいちばん上。写真が無ければ(6)の水玉と地図のカード。
///    動画(1.8.0 (14))を選ぶと、カードは動画に重ねる透明なステッカーになり(`ShareCardModel.isVideoSticker`)、サイズは縦長に決まる。
///    上限(1.8.1 (6)から2分。それまでは30秒)より長い動画は、プレビューの下のスライダーで使う部分を選ぶ。シェアは動画を書き出してから共有シートへ(`ShareVideoExportController`)。
///    プレビューの左上のボタンで再生・一時停止を切り替え、アプリに戻ったら一時停止にしていなければ流し直す(1.8.0 (19)、`ShareVideoPlayback`)。
///    1.8.0 (25)から写真・動画を4つまで選べる(`ShareBackgroundSet`)。2つ以上ならプレビューを左右にめくって切り替え(`ShareCardPagedPreview`)、
///    下の選択肢は全部で同じものを使い、ポリゴンとテキストの位置だけを1つずつ動かす。シェアはまとめて書き出して共有シートを1つ開く
///    (`ShareBatchExportController`)。1つだけなら(24)までと同じ。
/// 2. シェアするタイプ(`ShareCardPurpose`): 旅の写真 / 県の制覇率 / 全国の制覇率。
///    - 旅の写真: 街から開いたら、ポリゴン内容で街か県かが決まる(1.8.0 (17)。(16)までは写真の下の「〇〇市 / 〇〇県」)。
///      市区町村だけ・県の中の位置なら街のカード、都道府県だけなら県のカード(その県の外形を塗り、全国の都道府県を数える。1.8.0 (18))。
///    - 県の制覇率: 都道府県・政令指定都市を選ぶ1行と、その中の市区町村(区)の塗り。
///    - 全国の制覇率: 日本地図の塗り(市区町村まで / 都道府県だけ)。
/// 3. レイアウト(写真・動画を敷いたときだけ、1.8.0 (14)): 標準・小さい箱・縦書き・線の地図。
///    箱を使うレイアウト(標準・小さい箱)のときだけ、その下に小さく箱の見た目(アプリの色・白の線・黒の線。(13)〜(18)の枠線は(19)で消し、いつも「なし」)、
///    ポリゴン「大きく」なら並び(上下・左右・重ねる、1.8.0 (17))。
/// 4. ポリゴンについて(写真・動画を敷いたときだけ): ポリゴンの表示(大きく / 文章の横 / なし)と、
///    街から開いた旅の写真ならポリゴン内容(市区町村だけ / 県の中の位置 / 都道府県だけ。政令指定都市の区は市の中の位置、
///    東京23区は23区内の位置も(1.8.0 (22))。写真が無くても出す。街か県のカードかも決める)と、
///    県の中の位置・市の中の位置なら「市区町村の線」(初期値オフ。オフなら県の外形と街の塗りとピンだけ、1.8.0 (19))。縦書き・線の地図でも表示を選べる(大きく・文章の横はそのレイアウトの決まった所に線の地図、なしなら添えない)。
/// 5. テキストについて: 街のカードのテキスト内容(なし(初訪問)・みどころ・都市伝説・スポット)、初訪問なら情報(全国・県内・年月日、1.8.0 (12))、
///    スポットなら載せるスポット(マスタのスポットと、最後に「カスタム」。カスタムはスポット名と説明を30文字まで書く、1.8.0 (18))と
///    「説明を表示」(オフならスポット名だけ、1.8.0 (19))、
///    写真・動画を2つ以上敷いたときのカスタムは写真ごと(1.8.1 (5))。2枚目以降は1枚目のものを引き継ぎ、その写真で書き換えたらその写真だけになる
///    (`ShareBackgroundSet.customSpot(of:first:)`)。入力欄は今見ている写真のものを書き換える。
///    写真・動画を敷いたときは書体(ゴシック・明朝、1.8.0 (13))。選ぶものが無ければ見出しごと出さない。
/// 6. 縦長 / 正方形(`ShareCardSheetScaffold`)。
/// 写真を敷いたカードは、プレビューのタップ・ドラッグ・ピンチでまとまりを動かす(`ShareCardInteractivePreview`)。
/// ドラッグはポリゴンとテキスト(箱)の触った方だけを動かし(1.8.0 (17))、動かしたらプレビューの角の↺で初めの位置に戻せる。
/// 動かした位置は、内容・範囲・ポリゴンの種類を変えたら初めの位置に戻す(そのカードのためのものなので)。
/// 写真・箱の見た目・大きさ・書体・ポリゴン・位置の見せ方は、内容を変えてもそのまま残す(写真と位置のほかは最後に選んだものを覚えておく)。
///
/// 何を描くか(内容・範囲・種類・塗り)は`ShareCardChoice`→`ShareCardSelection`、その中身の作り方は`ShareCardSubjectFactory`、
/// 見た目は`ShareCardModel`にまとめ、この画面は選択肢の並びと読み込みのきっかけだけを持つ。
/// 集計は開いた場所から受け取らず、この画面で訪問記録から求める。どこから開いても同じ候補・同じ数字になるようにするため
/// (件数が変わらない限り`SavedPlacesStore`がキャッシュするので、範囲や形を変えても数え直さない)。
struct ShareCardSheet: View {
    let entry: ShareCardSheetEntry
    /// マップ画面から受け取る。渡されなければ環境のもの、それも無ければこの画面で作ったものを使う。
    let silhouetteStore: SilhouetteMapStore?

    @Environment(SilhouetteMapStore.self) private var environmentStore: SilhouetteMapStore?
    /// アプリに戻ったときに動画のプレビューを流し直すのに使う(1.8.0 (19))。
    @Environment(\.scenePhase) private var scenePhase
    /// 集計に使う列だけ読む(`Municipality.summaryDescriptor`)。シートを開く瞬間に固まらないように。
    @Query(Municipality.summaryDescriptor()) private var municipalities: [Municipality]
    @Query private var savedPlaces: [SavedPlace]
    @Query private var visitedPrefectures: [VisitedPrefecture]
    @State private var summaryStore = SavedPlacesStore()
    @State private var fallbackStore = SilhouetteMapStore()
    /// 地図の下に敷く本物の地図。この画面を開いている間だけ持つ。
    @State private var snapshotStore = ShareMapSnapshotStore()

    // MARK: 何を描くか

    @State private var choice: ShareCardChoice
    @State private var isTownMapLoaded = false
    /// 地図の読み込みを終えた範囲。読み込みに失敗した都道府県・政令指定都市も含む(地図なしのカードで描く)。
    @State private var loadedScopes: Set<ShareScope> = []

    // MARK: 見た目

    @State private var size: ShareCardSize = .story
    /// 写真ライブラリで選んだもの(4つまで、選んだ順)。読み込んだら`backgrounds`に置き換える。
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var backgroundLoadID = UUID()
    /// 背景に敷く写真・動画と、今プレビューで見ているもの(1.8.0 (25))。位置も1つずつここに持つ。
    @State private var backgrounds: ShareBackgroundSet
    /// 写真・動画を読み込めなかったときの案内。
    @State private var photoErrorMessage: String?
    @State private var isLoadingVideo = false
    @State private var playback = ShareVideoPlayback()
    @State private var videoExporter = ShareVideoExportController()
    @State private var batchExporter = ShareBatchExportController()
    @AppStorage(ShareCardBoxStyle.storageKey) private var boxStyle: ShareCardBoxStyle = .defaultStyle
    @AppStorage(ShareCardArrangement.storageKey) private var arrangement: ShareCardArrangement = .defaultArrangement
    /// ポリゴン「大きく」のときのポリゴンとテキストの並び(1.8.0 (17))。
    @AppStorage(ShareCardStacking.storageKey) private var stacking: ShareCardStacking = .defaultStacking
    @AppStorage(ShareCardShapeMode.storageKey) private var shapeMode: ShareCardShapeMode = .defaultMode
    /// 「県の中の位置」で、ほかの市区町村の線を描くか(1.8.0 (19))。初めはオフ。
    @AppStorage(ShareCardShapeMode.showsMunicipalityLinesStorageKey) private var showsMunicipalityLines = false
    @AppStorage(ShareCardPolygonStyle.storageKey) private var polygonStyle: ShareCardPolygonStyle = .defaultStyle
    @AppStorage(ShareCardTypeface.storageKey) private var typeface: ShareCardTypeface = .defaultTypeface
    /// 初訪問のカードの箱に載せる情報(全国の踏破率・県内の踏破率・年月日、1.8.0 (12))。
    @AppStorage(ShareCardInfoLine.storageKey) private var infoLine: ShareCardInfoLine = .defaultLine
    /// スポットの「カスタム」で書いたスポット名と説明(1.8.0 (18))。最後に書いたものを覚えておく(街ごとには分けない)。
    @AppStorage(ShareCardCustomSpot.nameStorageKey) private var customSpotName = ""
    @AppStorage(ShareCardCustomSpot.detailStorageKey) private var customSpotDetail = ""
    /// スポットの「説明を表示」(1.8.0 (19))。オフならスポット名だけを載せる。最後に選んだものを覚えておく。
    @AppStorage(ShareCardSpotChoice.showsDetailStorageKey) private var showsSpotDetail = true
    /// 今描いているカード。写真を敷いたカードのプレビューは、このカードを位置だけ差し替えて描く。
    @State private var model: ShareCardModel?
    /// 写真を2つ以上敷いたとき、1枚目と違うカスタム(1.8.1 (5))を載せる写真の中身。ほかの写真は`model`の中身のまま。
    @State private var pageSubjects: [UUID: ShareCardSubject] = [:]
    @State private var rendered: RenderedShareCard?
    /// `rendered`を書き出したときのカスタムの文字。文字だけが変わったときは、打ち終わるまで書き出しを待つ。
    @State private var renderedText: TypedText?

    // MARK: 位置

    /// 写真・動画が無いときの位置。写真が無いカードは位置を使わないが、カードには入れておく。
    /// 写真・動画を敷いたときの位置は、1つずつ`backgrounds`に持つ(`position`)。
    @State private var fallbackPosition: ShareCardPosition = .initial
    /// プレビューの上で指を動かしている間。スクロールを止め、画像の書き出しは離すまで待つ。
    @State private var isInteracting = false

    private let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "ShareCardSheet")

    /// - Parameters:
    ///   - initialPhoto: 初めから敷いておく写真。見本の画像(テスト)用で、ふだんはnil。
    ///   - initialBackgrounds: 初めから敷いておく写真・動画(1.8.0 (25)、見本の画像用)。`initialPhoto`より後に並ぶ。
    ///   - initialPage: 初めに見せる写真・動画の番号(0から、見本の画像用)。
    ///   - initialSpot: 初めに選んでおくスポット。見本の画像(テスト)用で、ふだんはマスタの最初のスポット。
    ///   - initialCustomSpots: 2枚目以降で書き換えておくカスタム(番号は0から、1.8.1 (5)の見本の画像用)。
    init(
        entry: ShareCardSheetEntry, silhouetteStore: SilhouetteMapStore? = nil, initialPhoto: UIImage? = nil,
        initialBackgrounds: [ShareBackgroundItem.Media] = [],
        initialPage: Int = 0,
        initialSpot: ShareCardSpotChoice = .first,
        initialCustomSpots: [Int: ShareCardCustomSpotSetting] = [:]
    ) {
        self.entry = entry
        self.silhouetteStore = silhouetteStore
        var choice = ShareCardChoice(purpose: ShareCardPurpose.initial(for: entry))
        choice.spot = initialSpot
        switch entry {
        case .region(let scope):
            if scope != .japan { choice.regionScope = scope }
        case .town(let subject, let initialKind):
            // 入口は`canShare`のときだけ出すので、出せる種類が無いことは無い。万一のときは何も描かない。
            choice.townKind = subject.initialKind(preferred: initialKind) ?? .highlights
        }
        _choice = State(initialValue: choice)
        let media = (initialPhoto.map { [ShareBackgroundItem.Media.photo($0)] } ?? []) + initialBackgrounds
        var backgrounds = ShareBackgroundSet(items: media.map { ShareBackgroundItem(media: $0, position: .initial) })
        for (page, setting) in initialCustomSpots where backgrounds.items.indices.contains(page) {
            backgrounds.setCustomSpot(setting, of: backgrounds.items[page].id)
        }
        if backgrounds.items.indices.contains(initialPage) {
            backgrounds.currentID = backgrounds.items[initialPage].id
        }
        _backgrounds = State(initialValue: backgrounds)
        if media.contains(where: { if case .video = $0 { true } else { false } }) {
            _size = State(initialValue: .story)
        }
    }

    private var store: SilhouetteMapStore { silhouetteStore ?? environmentStore ?? fallbackStore }

    /// 今プレビューで見ている写真(動画なら nil)。
    private var photo: UIImage? { backgrounds.current?.photo }
    /// 今プレビューで見ている動画(1.8.0 (14))。カードは動画に重ねるステッカーになる。
    private var video: ShareVideoClip? { backgrounds.current?.video }

    /// まとまりの位置とポリゴンの大きさ。写真・動画を敷いていれば今見ているものの位置(1つずつ持つ、1.8.0 (25))。シェアする画像にも使う。
    private var position: ShareCardPosition {
        get { backgrounds.currentPosition ?? fallbackPosition }
        nonmutating set {
            if backgrounds.current != nil {
                backgrounds.currentPosition = newValue
            } else {
                fallbackPosition = newValue
            }
        }
    }

    private var positionBinding: Binding<ShareCardPosition> {
        Binding(get: { position }, set: { position = $0 })
    }

    private var townSubject: MunicipalityShareSubject? {
        if case .town(let subject, _) = entry { return subject }
        return nil
    }

    private var factory: ShareCardSubjectFactory {
        ShareCardSubjectFactory(store: store, townSubject: townSubject, loadedScopes: loadedScopes, isTownMapLoaded: isTownMapLoaded)
    }

    var body: some View {
        let summary = summaryStore.summary(municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures)
        let candidates = ShareScopeCandidates(summary: summary, including: includedScope)
        // 覚えている「ポリゴン内容」が、この街で選べないもの(区でない街の市の中の位置)なら県の中の位置で描く(1.8.0 (22))。
        let effectiveShapeMode = townSubject?.target.availableShapeMode(shapeMode) ?? shapeMode
        let selection = makeSelection(candidates: candidates, shapeMode: effectiveShapeMode)
        let factory = factory
        let backdropKey = factory.backdropKey(for: selection, size: size)
        let isMapReady = factory.isMapReady(for: selection)
        let hasBackground = !backgrounds.isEmpty
        // 「ポリゴン内容」は街のカードだけが選ぶ。県・政令市は写真が無いときだけ日本の中の位置を添える(`ShareCardSelection.shapePlace`)。
        // 縦書き・線の地図の線の地図も、この形を使う。
        let shapePlace = selection.shapePlace(chosen: effectiveShapeMode, hasBackground: hasBackground)
        let usesLocation = shapePlace.usesSurroundingMap
        let locationShape = usesLocation ? factory.locationShape(for: selection, place: shapePlace, showsMunicipalityLines: showsMunicipalityLines) : nil
        ShareCardSheetScaffold(
            navigationTitle: navigationTitle,
            footnote: footnote(for: selection),
            rendered: rendered,
            size: $size,
            isScrollDisabled: isInteracting,
            isSizeLocked: backgrounds.hasVideo
        ) {
            VStack(spacing: 6) {
                let isVideoPaused = Binding(get: { playback.isPausedByUser }, set: { playback.setPaused($0) })
                if backgrounds.isMultiple, let model {
                    ShareCardPagedPreview(
                        pages: pagedPreviewPages(base: model),
                        currentID: $backgrounds.currentID,
                        position: positionBinding(of:),
                        isInteracting: $isInteracting,
                        initialPosition: .initial(for: arrangement),
                        player: playback.player,
                        isVideoPaused: isVideoPaused
                    )
                } else {
                    ShareCardInteractivePreview(
                        model: model, rendered: rendered, size: size, position: positionBinding, isInteracting: $isInteracting,
                        initialPosition: .initial(for: arrangement),
                        video: video.map { (player: playback.player as AVPlayer, poster: nil, displaySize: $0.displaySize) },
                        isVideoPaused: isVideoPaused
                    )
                }
                if let video, video.needsTrimming {
                    ShareVideoRangeSlider(clip: Binding(get: { self.video ?? video }, set: { backgrounds.setCurrentClip($0) })) {
                        playback.play(self.video)
                    }
                }
            }
        } controls: {
            ShareCardPhotoControls(
                pickerItems: $pickerItems, hasPhoto: backgrounds.items.contains { $0.photo != nil }, hasVideo: backgrounds.hasVideo,
                onRemove: removeBackgrounds, isLoadingVideo: isLoadingVideo, errorMessage: photoErrorMessage
            )
            VStack(alignment: .leading, spacing: 8) {
                purposeControls(candidates: candidates)
            }
            // レイアウト・ポリゴンを選べるのは写真・動画を敷いたときだけ。写真が無いカードは(6)の地図の枠と箱の並びが決まっていて、
            // 箱はアプリの色で描く(`ShareCardModel.effectiveBoxStyle`)。
            if hasBackground {
                ShareCardArrangementControls(
                    arrangement: $arrangement, boxStyle: $boxStyle, stacking: $stacking,
                    showsStacking: polygonStyle == .large
                )
            }
            // ポリゴン内容は街のカードか県のカードかも決めるので、写真が無くても出す(写真が無いときはポリゴンの表示を出さない)。
            ShareCardPolygonControls(
                polygonStyle: $polygonStyle,
                shapeMode: Binding(get: { effectiveShapeMode }, set: { shapeMode = $0 }),
                showsMunicipalityLines: $showsMunicipalityLines,
                shapeModeOptions: townSubject?.target.shapeModeOptions ?? ShareCardShapeMode.allCases,
                shapeModeTitle: { townSubject?.target.title(of: $0) ?? $0.title },
                showsPolygonStyle: hasBackground,
                canChoosePlace: choice.canChoosePolygonContent(hasTown: townSubject != nil)
            )
            textControls(selection: selection, hasBackground: hasBackground)
        } footer: {
            if backgrounds.isMultiple {
                ShareBatchExportButton(
                    state: batchExporter.state, count: backgrounds.items.count, isReady: model != nil && !isInteracting,
                    onExport: exportAll, onCancel: batchExporter.cancel
                )
            } else if video != nil {
                ShareVideoExportButton(
                    state: videoExporter.state, isReady: model?.isVideoSticker == true && !isInteracting,
                    onExport: exportVideo, onCancel: videoExporter.cancel
                )
            } else {
                ShareCardShareButton(rendered: rendered)
            }
        }
        // 動かした位置はそのカードのためのもの。内容・範囲・ポリゴンの種類・レイアウトを変えたら、どの写真・動画も初めの位置に戻す。
        // 写真・動画を選び直したときは、選んだものを初めの位置で並べる(`replaceBackgrounds`)。
        .onChange(of: PositionScope(
            selection: selection, polygonStyle: polygonStyle, arrangement: arrangement, stacking: stacking
        )) {
            resetPositions()
        }
        .onAppear {
            resetPositions()
            // 初めから動画を敷いて開いたとき(見本)も流す。ふだんは開いてから選ぶので、下の`onChange(of: video)`で流れる。
            playback.play(video)
        }
        .onChange(of: video) {
            playback.play(video)
        }
        // アプリを切り替えるとiOSが再生を止めるので、戻ったら一時停止にしていなければ流し直す(1.8.0 (19))。
        .onChange(of: scenePhase) {
            playback.handleScenePhase(scenePhase)
        }
        .onDisappear {
            videoExporter.cancel()
            batchExporter.cancel()
            playback.stop()
            ShareVideoStorage.removeAll()
        }
        .task(id: townSubject?.target) {
            guard let townTarget = townSubject?.target else { return }
            await townTarget.loadMap(in: store)
            isTownMapLoaded = true
        }
        .task(id: selection.mapScope) {
            guard let scope = selection.mapScope else { return }
            await loadMap(for: scope, summary: summary)
        }
        .task(id: LocationRequest(target: selection.target, place: shapePlace)) {
            guard usesLocation else { return }
            await factory.loadLocationMap(for: selection, place: shapePlace)
        }
        // 写真を敷いている間は地図が見えないので撮らない。写真を外したら、その時の範囲・形で撮る。
        .task(id: BackdropRequest(key: backdropKey, isMapReady: isMapReady, needsMap: !hasBackground)) {
            guard !hasBackground, let backdropKey, let map = factory.silhouetteMap(for: selection) else { return }
            await snapshotStore.loadBackdropIfNeeded(for: backdropKey, map: map)
        }
        .task(id: pickerItems) { await loadBackgrounds() }
        // 地図の読み込みが終わったとき・本物の地図が届いたとき・選択肢や数を変えたときに描き直す。
        // 指で動かしている間は位置を鍵に入れない(1コマごとに画像を書き出さないため。プレビューは`ShareCardInteractivePreview`が描く)。
        .task(id: RenderKey(
            selection: selection, size: size, isMapReady: isMapReady,
            hasBackdrop: backdropKey.flatMap(snapshotStore.backdrop(for:)) != nil,
            photoID: photo.map(ObjectIdentifier.init), videoURL: video?.url, boxStyle: boxStyle, arrangement: arrangement, typeface: typeface,
            polygonStyle: polygonStyle, stacking: stacking,
            position: isInteracting ? nil : position,
            shapePlace: shapePlace, hasLocationShape: locationShape != nil, showsMunicipalityLines: showsMunicipalityLines, infoLine: infoLine, customSpot: customSpot,
            showsSpotDetail: showsSpotDetail, pageCustomSpots: pageCustomSpots(for: selection),
            visitedCount: summary.progress.visited, visitedPrefectureCount: summary.visitedPrefectureCount
        )) {
            guard let subject = factory.subject(
                for: selection, summary: summary, hasPhoto: hasBackground, infoLine: infoLine, customSpot: customSpot,
                showsSpotDetail: showsSpotDetail
            ) else {
                model = nil
                pageSubjects = [:]
                rendered = nil
                return
            }
            // 1枚目と違うカスタムを載せる写真だけ、中身を作り直す(1.8.1 (5))。
            pageSubjects = pageCustomSpots(for: selection).reduce(into: [:]) { subjects, page in
                subjects[page.id] = factory.subject(
                    for: selection, summary: summary, hasPhoto: hasBackground, infoLine: infoLine, customSpot: page.setting.spot,
                    showsSpotDetail: page.setting.showsDetail
                )
            }
            let model = ShareCardModel(
                // 動画は縦長だけ(ストーリーズ向け)。写真より動画を優先する(選んだ方に置き換えるので、両方あることは無い)。
                subject: subject, size: video == nil ? size : .story, photo: video == nil ? photo : nil, isVideoSticker: video != nil,
                // 写真・動画があるときは本物の地図を使わない。
                backdrop: hasBackground ? nil : backdropKey.flatMap(snapshotStore.backdrop(for:)),
                boxStyle: boxStyle, arrangement: arrangement, polygonStyle: polygonStyle, stacking: stacking, position: position,
                locationShape: locationShape,
                typeface: typeface
            )
            self.model = model
            // 動画はシェアするときに書き出すので、ここでは画像にしない(プレビューは`ShareCardInteractivePreview`が描く)。
            // 2つ以上を敷いたときも、シェアするときにまとめて書き出す(`exportAll`)。
            guard video == nil, !backgrounds.isMultiple else {
                rendered = nil
                return
            }
            guard !isInteracting else { return }
            // カスタムの文字を打っている間は、1文字ごとに画像(1080×1920)を書き出さない。打つ手が止まってから描く。
            // 書き出しはメインスレッドで行うので、1文字ごとに描くと文字入力がもたつく。
            // 文字が変わるたびにこのタスクは取り消されるので、待っている間に次の文字が来れば前の書き出しはしない。
            let text = TypedText(customSpot: customSpot, pageCustomSpots: pageCustomSpots(for: selection))
            if let renderedText, renderedText != text {
                do {
                    try await Task.sleep(for: Self.typingRenderDelay)
                } catch {
                    return
                }
            }
            renderedText = text
            rendered = ShareCardRenderer.render(model)
        }
    }

    /// カスタムの文字を打ち終えたとみなすまでの間。
    private static let typingRenderDelay: Duration = .milliseconds(350)

    private var customSpot: ShareCardCustomSpot {
        ShareCardCustomSpot(name: customSpotName, detail: customSpotDetail)
    }

    // MARK: - 写真ごとのカスタム(1.8.1 (5))

    /// 1枚目のカスタム(保存しているもの)。2枚目以降は書き換えるまでこれを引き継ぐ。
    private var firstCustomSpot: ShareCardCustomSpotSetting {
        ShareCardCustomSpotSetting(spot: customSpot, showsDetail: showsSpotDetail)
    }

    /// 1枚目と違うカスタムを載せる写真。カスタムを選んで2つ以上敷いたときだけ(ほかは全部の写真で同じ中身)。
    private func pageCustomSpots(for selection: ShareCardSelection) -> [PageCustomSpot] {
        guard backgrounds.isMultiple, selection.target == .town, selection.townKind == .spots, selection.spot == .custom else { return [] }
        let first = firstCustomSpot
        return backgrounds.items.compactMap { item in
            let setting = backgrounds.customSpot(of: item.id, first: first)
            return setting == first ? nil : PageCustomSpot(id: item.id, setting: setting)
        }
    }

    /// 今見ている写真のカスタム。入力欄・「説明を表示」はこれを書き換える。
    /// 1枚目(1つだけのとき・写真が無いときも)なら保存に書き、2枚目以降ならその写真だけのものにする。
    private var currentCustomSpotBinding: Binding<ShareCardCustomSpotSetting> {
        // 見ている写真を入力欄を作った時点で決めておく。めくった後に前の写真の入力欄が書いても、前の写真に書く(`ShareCardCustomSpotFields`)。
        let pageID = backgrounds.isMultiple ? backgrounds.currentID : nil
        return Binding(
            get: {
                guard let pageID else { return firstCustomSpot }
                return backgrounds.customSpot(of: pageID, first: firstCustomSpot)
            },
            set: { newValue in
                if let pageID, !backgrounds.isFirst(pageID) {
                    backgrounds.setCustomSpot(newValue, of: pageID)
                    return
                }
                // 同じ値なら書かない(保存を書くとシェア画面が描き直されるため)。
                if customSpotName != newValue.spot.name { customSpotName = newValue.spot.name }
                if customSpotDetail != newValue.spot.detail { customSpotDetail = newValue.spot.detail }
                if showsSpotDetail != newValue.showsDetail { showsSpotDetail = newValue.showsDetail }
            }
        )
    }

    private var navigationTitle: String {
        if let townSubject { return "\(townSubject.target.name)をシェア" }
        return "地図をシェア"
    }

    private func footnote(for selection: ShareCardSelection) -> String {
        if backgrounds.hasVideo {
            return "動画は元の画質・解像度のまま、音声もそのままにステッカーを重ねて書き出します(\(ShareVideoClip.maximumDurationText)まで)。ステッカーには選んだ数字や話題だけが入り、訪れた場所や時刻は入りません。"
        }
        return switch selection.target {
        case .region:
            "画像には塗った地図と件数だけが入ります。ピン・住所・訪れた日時、写真の位置情報は入りません。"
        case .town where selection.townKind == .firstVisit:
            "画像には街の名前と形、選んだ踏破率か日付だけが入ります。訪れた場所や時刻、写真の位置情報は入りません。"
        case .town:
            "画像には街の名前と形、選んだ話題だけが入ります。訪れた日時や場所、写真の位置情報は入りません。"
        }
    }

    // MARK: - 範囲

    /// 候補の一覧に必ず入れる範囲。開いた画面の範囲(市区町村から開いたらその県)が候補とずれないようにする。
    private var includedScope: ShareScope? {
        switch entry {
        case .region(let scope): scope
        case .town(let subject, _): .prefecture(code: String(subject.target.code.prefix(2)))
        }
    }

    private func makeSelection(candidates: ShareScopeCandidates, shapeMode: ShareCardShapeMode) -> ShareCardSelection {
        choice.selection(
            shapeMode: shapeMode,
            townPrefectureCode: townSubject.map { String($0.target.code.prefix(2)) },
            prefectureCodes: candidates.prefectures.map(\.code),
            designatedCityCodes: candidates.designatedCities.map(\.code)
        )
    }

    // MARK: - シェアするタイプ

    @ViewBuilder
    private func purposeControls(candidates: ShareScopeCandidates) -> some View {
        let purposes = ShareCardPurpose.available(
            hasTown: townSubject != nil, hasPrefectures: !candidates.prefectures.isEmpty,
            hasDesignatedCities: !candidates.designatedCities.isEmpty
        )
        // まだどこも訪れていないとき(全国しか無いとき)は、内容の選択を出さない。
        if purposes.count > 1 {
            ShareCardSegmentedControl(title: "シェアするタイプ", selection: $choice.purpose, options: purposes, label: \.title)
        }
        switch purposes.contains(choice.purpose) ? choice.purpose : .japanProgress {
        case .trip:
            tripControls(candidates: candidates)
        case .prefectureProgress:
            regionPicker(candidates: candidates, includesDesignatedCities: true)
        case .japanProgress:
            // 塗りの単位を選べるのは全国だけ。都道府県・政令指定都市は区画がそのまま市区町村・区になる。
            ShareCardSegmentedControl(title: "塗り", selection: $choice.fill, options: ShareCardFill.allCases, label: \.title)
        }
    }

    /// 旅の写真。街から開いたら選ぶものは無い(街か県かは「ポリゴン内容」で決める、1.8.0 (17))。それ以外から開いたら県を選ぶ1行。
    @ViewBuilder
    private func tripControls(candidates: ShareScopeCandidates) -> some View {
        if townSubject == nil {
            regionPicker(candidates: candidates, includesDesignatedCities: false)
        }
    }

    // MARK: - テキスト

    /// 「テキストについて」(1.8.0 (15))。街のカードのテキスト内容・情報・載せるスポットと、写真・動画を敷いたときの書体。選ぶものが無ければ出さない。
    @ViewBuilder
    private func textControls(selection: ShareCardSelection, hasBackground: Bool) -> some View {
        let townSubject = selection.target == .town ? self.townSubject : nil
        let kinds = townSubject?.availableKinds ?? []
        let showsKinds = kinds.count > 1
        // 情報は初訪問のカード(文章「なし」)だけにある(出す条件は(12)から同じ)。
        let showsInfo = townSubject != nil && selection.townKind == .firstVisit
        let spots = selection.townKind == .spots ? townSubject?.spots ?? [] : []
        // 「カスタム」があるので、マスタのスポットが1件でも選べるようにする(1.8.0 (18)。(17)までは2件以上のときだけ)。
        let showsSpots = !spots.isEmpty
        if showsKinds || showsInfo || showsSpots || hasBackground {
            ShareCardLabeledControl("テキストについて") {
                if showsKinds {
                    ShareCardSubRow("テキスト内容") {
                        ShareCardChips(selection: $choice.townKind, options: kinds, label: \.textTitle)
                    }
                }
                if showsInfo {
                    ShareCardSubRow("情報") {
                        ShareCardSegmentedPicker(title: "情報", selection: $infoLine, options: ShareCardInfoLine.allCases, label: \.title)
                    }
                }
                if showsSpots {
                    ShareCardSubRow("スポット") {
                        VStack(alignment: .leading, spacing: 6) {
                            ShareCardMenuPicker(
                                title: "載せるスポット", selection: $choice.spot,
                                options: spots.enumerated().map { (ShareCardSpotChoice.listed(index: $0.offset), $0.element.name) }
                                    + [(ShareCardSpotChoice.custom, "カスタム")]
                            )
                            if choice.spot == .custom {
                                let setting = currentCustomSpotBinding
                                if backgrounds.isMultiple, let pageID = backgrounds.currentID,
                                   let pageIndex = backgrounds.items.firstIndex(where: { $0.id == pageID }) {
                                    ShareCardCustomSpotPageNote(
                                        pageNumber: pageIndex + 1, followsFirst: backgrounds.followsFirstCustomSpot(pageID),
                                        onFollowFirst: { backgrounds.followFirstCustomSpot(of: pageID) }
                                    )
                                }
                                // めくったら入力欄を作り直し、その写真の文字を出す(書きかけの文字は前の写真に残す)。
                                ShareCardCustomSpotFields(name: setting.spot.name, detail: setting.spot.detail)
                                    .id(backgrounds.isMultiple ? backgrounds.currentID : nil)
                                // オフならスポット名だけ(行うこと・説明を載せない、1.8.0 (19))。カスタムは写真ごと(1.8.1 (5))。
                                ShareCardSmallToggle(title: "説明を表示", isOn: setting.showsDetail)
                            } else {
                                // オフならスポット名だけ(行うこと・説明を載せない、1.8.0 (19))。
                                ShareCardSmallToggle(title: "説明を表示", isOn: $showsSpotDetail)
                            }
                        }
                    }
                }
                if hasBackground {
                    ShareCardSubRow("書体") {
                        ShareCardSegmentedPicker(title: "書体", selection: $typeface, options: ShareCardTypeface.allCases, label: \.title)
                    }
                }
            }
        }
    }

    /// 都道府県(県の制覇率なら政令指定都市も)を選ぶ1行。候補が無ければ出さない。
    @ViewBuilder
    private func regionPicker(candidates: ShareScopeCandidates, includesDesignatedCities: Bool) -> some View {
        let prefectureCodes = candidates.prefectures.map(\.code)
        let townPrefectureCode = townSubject.map { String($0.target.code.prefix(2)) }
        let current: ShareScope? = includesDesignatedCities
            ? choice.progressScope(
                townPrefectureCode: townPrefectureCode, prefectureCodes: prefectureCodes,
                designatedCityCodes: candidates.designatedCities.map(\.code)
            )
            : choice.tripPrefectureCode(townPrefectureCode: nil, prefectureCodes: prefectureCodes).map { .prefecture(code: $0) }
        if let current {
            ShareCardRegionPicker(
                candidates: candidates,
                selection: Binding(get: { current }, set: { choice.regionScope = $0 }),
                includesDesignatedCities: includesDesignatedCities
            )
        }
    }

    // MARK: - 読み込み

    private struct BackdropRequest: Hashable {
        let key: ShareMapSnapshotStore.Key?
        let isMapReady: Bool
        let needsMap: Bool
    }

    private struct LocationRequest: Hashable {
        let target: ShareCardTarget
        /// 市の中の位置と県の中の位置で読む地図が違うので、選んだものごとに読む(1.8.0 (22))。
        let place: ShareCardShapeMode
    }

    private struct PositionScope: Equatable {
        let selection: ShareCardSelection
        let polygonStyle: ShareCardPolygonStyle
        let arrangement: ShareCardArrangement
        let stacking: ShareCardStacking
    }

    /// 1枚目と違うカスタムを載せる写真と、その設定(1.8.1 (5))。
    /// カスタムの文字(1枚目と2枚目以降)。
    private struct TypedText: Equatable {
        let customSpot: ShareCardCustomSpot
        let pageCustomSpots: [PageCustomSpot]
    }

    private struct PageCustomSpot: Hashable {
        let id: UUID
        let setting: ShareCardCustomSpotSetting
    }

    private struct RenderKey: Hashable {
        let selection: ShareCardSelection
        let size: ShareCardSize
        let isMapReady: Bool
        let hasBackdrop: Bool
        let photoID: ObjectIdentifier?
        let videoURL: URL?
        let boxStyle: ShareCardBoxStyle
        let arrangement: ShareCardArrangement
        let typeface: ShareCardTypeface
        let polygonStyle: ShareCardPolygonStyle
        let stacking: ShareCardStacking
        /// 指で動かしている間はnil(離したときに描き直す)。
        let position: ShareCardPosition?
        let shapePlace: ShareCardShapeMode
        let hasLocationShape: Bool
        let showsMunicipalityLines: Bool
        let infoLine: ShareCardInfoLine
        /// スポットの「カスタム」の文字。書き換えたら描き直す(位置は戻さない、`PositionScope`には入れない)。
        let customSpot: ShareCardCustomSpot
        let showsSpotDetail: Bool
        /// 2枚目以降で書き換えたカスタム(1.8.1 (5))。書き換えたら描き直す。
        let pageCustomSpots: [PageCustomSpot]
        /// 初訪問・全国の都道府県のカードに載せる数。記録が増えたら描き直す。
        let visitedCount: Int
        let visitedPrefectureCount: Int
    }

    /// 選んだ範囲の地図を用意する。読み込みを終えたら(失敗しても)`loadedScopes`に入れて描けるようにする。
    private func loadMap(for scope: ShareScope, summary: ExplorationSummary) async {
        switch scope {
        case .japan:
            await store.loadShareCardMapsIfNeeded()
        case .prefecture(let code):
            await store.loadSharePrefectureMapIfNeeded(code: code)
        case .designatedCity(let code):
            let wardCodes = summary.designatedCities.first { $0.code == code }.map { Set($0.wards.map(\.code)) } ?? []
            await store.loadShareDesignatedCityMapIfNeeded(cityCode: code, wardCodes: wardCodes)
        }
        // 範囲を切り替えて読み込みが取り消されたときは、まだ読み込んでいないので入れない。
        guard !Task.isCancelled else { return }
        loadedScopes.insert(scope)
    }

    /// 選んだ写真・動画を、選んだ順に読み込む(写真は`ShareCardPhotoLoader`、動画は1.8.0 (14)から)。
    /// 読み込めたものだけで背景を置き換え、動画が入っていればサイズを縦長にする。1つも読めなければ今の背景のまま案内を出す。
    private func loadBackgrounds() async {
        guard !Task.isCancelled else { return }
        let loadID = UUID()
        backgroundLoadID = loadID
        let items = Array(pickerItems.prefix(ShareBackgroundSet.maximumCount))
        // 「外す」で空にしたときは、外す処理(`removeBackgrounds`)が片付けている。
        guard !items.isEmpty else {
            isLoadingVideo = false
            return
        }
        photoErrorMessage = nil
        let includesVideo = items.contains { !Self.isPhoto($0) }
        isLoadingVideo = includesVideo
        // この要求で作った写しだけを管理する。次の要求や共有用の書き出しを消さない。
        var unclaimedVideos: [URL] = []
        defer {
            if backgroundLoadID == loadID { isLoadingVideo = false }
            for url in unclaimedVideos { removeVideoFile(url) }
        }
        var media: [ShareBackgroundItem.Media] = []
        var failedCount = 0
        for item in items {
            guard !Task.isCancelled, backgroundLoadID == loadID else { return }
            do {
                if Self.isPhoto(item) {
                    media.append(.photo(try await ShareCardPhotoLoader.load(item)))
                } else {
                    guard let file = try await item.loadTransferable(type: ShareVideoFile.self) else {
                        throw ShareVideoExporter.ExportError.noVideoTrack
                    }
                    unclaimedVideos.append(file.url)
                    try Task.checkCancellation()
                    let clip = try await ShareVideoClip.load(url: file.url)
                    try Task.checkCancellation()
                    media.append(.video(clip, poster: await ShareVideoPoster.make(for: clip)))
                }
            } catch {
                guard !Task.isCancelled else { return }
                logger.error("写真・動画を読み込めませんでした: \(String(describing: error), privacy: .public)")
                failedCount += 1
            }
        }
        guard !Task.isCancelled, backgroundLoadID == loadID, items == pickerItems else { return }
        guard !media.isEmpty else {
            photoErrorMessage = includesVideo ? "動画を読み込めませんでした" : "写真を読み込めませんでした"
            return
        }
        if failedCount > 0 {
            photoErrorMessage = "読み込めなかった\(failedCount)つを除きました"
        }
        replaceBackgrounds(with: media)
        let adopted = Set(backgrounds.items.compactMap(\.video?.url))
        unclaimedVideos.removeAll { adopted.contains($0) }
    }

    /// 写真として読むか。Live Photosは写真(静止画)として扱う。写真でなければ動画。
    private static func isPhoto(_ item: PhotosPickerItem) -> Bool {
        item.supportedContentTypes.contains { $0.conforms(to: .image) }
    }

    /// 背景を選び直したものに置き換える。書き出し中なら止め、前の動画の写し(一時ファイル)を消す。
    private func replaceBackgrounds(with media: [ShareBackgroundItem.Media]) {
        videoExporter.cancel()
        batchExporter.cancel()
        removeVideoFiles()
        backgrounds.replace(with: media, initialPosition: .initial(for: arrangement))
        if backgrounds.hasVideo {
            size = .story
        }
    }

    /// 写真・動画を全部外す。書き出し中なら止める。
    private func removeBackgrounds() {
        videoExporter.cancel()
        batchExporter.cancel()
        removeVideoFiles()
        backgrounds.removeAll()
        pickerItems = []
    }

    /// 今の背景の動画の写し(一時ファイル)を消す。書き出した動画は、共有し終えるまで残すため消さない(画面を閉じたらまとめて消す)。
    private func removeVideoFiles() {
        for url in backgrounds.items.compactMap(\.video?.url) {
            removeVideoFile(url)
        }
    }

    private func removeVideoFile(_ url: URL) {
        guard url.deletingLastPathComponent().standardizedFileURL.path == ShareVideoStorage.directory.standardizedFileURL.path else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch CocoaError.fileNoSuchFile {
            // シートを閉じたときに既に消えている。
            return
        } catch {
            logger.error("動画の一時ファイルを消せませんでした: \(String(describing: error), privacy: .public)")
        }
    }

    private func resetPositions() {
        let initial = ShareCardPosition.initial(for: arrangement)
        backgrounds.resetPositions(to: initial)
        fallbackPosition = initial
    }

    private func positionBinding(of id: UUID) -> Binding<ShareCardPosition> {
        Binding(
            get: { backgrounds.position(of: id) ?? fallbackPosition },
            set: { backgrounds.setPosition($0, of: id) }
        )
    }

    // MARK: - 2つ以上の写真・動画(1.8.0 (25))

    /// 今のカード(`base`)に、写真・動画とその位置を1つずつ当てる。選択肢(内容・レイアウト・書体など)は全部で同じ。
    /// スポットの「カスタム」だけは写真ごとに違うことがある(1.8.1 (5)、`pageSubjects`)。
    private func pageModel(_ base: ShareCardModel, for item: ShareBackgroundItem) -> ShareCardModel {
        var model = base
        if let subject = pageSubjects[item.id] {
            model.subject = subject
        }
        model.photo = item.photo
        model.isVideoSticker = item.video != nil
        // 動画は縦長だけ(1つのときと同じ)。動画が入っているとサイズは縦長に決まっている。
        model.size = item.video == nil ? size : .story
        model.position = item.position
        model.backdrop = nil
        return model
    }

    private func pagedPreviewPages(base: ShareCardModel) -> [ShareCardPagedPreview.Page] {
        backgrounds.items.map { item in
            ShareCardPagedPreview.Page(
                id: item.id, model: pageModel(base, for: item),
                video: item.video.map { (displaySize: $0.displaySize, poster: item.poster) }
            )
        }
    }

    /// 全部を1つずつ書き出し、共有シートを1つ開く。
    private func exportAll() {
        guard let model else { return }
        let pages = backgrounds.items.map { ShareBatchExportPage(model: pageModel(model, for: $0), clip: $0.video) }
        batchExporter.export(pages, message: model.subject.shareText, title: model.subject.shareTitle)
    }

    /// 動画にステッカーを重ねて書き出し、共有シートを開く。位置は今プレビューで動かした所。
    private func exportVideo() {
        guard var model, let video else { return }
        model.position = position
        videoExporter.export(model, clip: video)
    }
}

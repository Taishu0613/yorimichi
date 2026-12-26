import SwiftData
import SwiftUI

/// 初訪問のお祝いのシートに置く、その街の初訪問のカードのプレビューと「シェアする」(1.8.0 (6))。
///
/// 記録した直後がいちばんシェアしたい時なので、シェア画面を開かなくても、できあがるカードを見てそのまま共有できるようにする。
/// 「シェアする」で共有するのはプレビューと同じ画像。シートの高さを抑えるため正方形のカードにする。
/// プレビューを押すと、写真や種類・形を変えられるシェア画面(`ShareCardSheet`)を開く。
///
/// 全国の集計とカードの描画は画面を止めるので、お祝いの文字とボタンが出終わるまで始めない。
/// 先に始めると、シートが開いたあと中身の無い白い画面で止まって見える。待つ間も同じ大きさの枠を置く。
struct FirstVisitCardPreview: View {
    let subject: MunicipalityShareSubject
    /// プレビューを押したとき。シェア画面を開く。
    let openEditor: () -> Void

    /// お祝いの登場(`MunicipalityFirstVisitSheet`、約0.8秒)が終わるまでの待ち時間。
    private static let entranceDuration: Duration = .milliseconds(900)

    @State private var isReady = false

    var body: some View {
        Group {
            if isReady {
                RenderedFirstVisitCard(subject: subject, openEditor: openEditor)
            } else {
                FirstVisitCardFrame(rendered: nil, openEditor: openEditor)
            }
        }
        .task {
            do { try await Task.sleep(for: Self.entranceDuration) } catch { return }
            isReady = true
        }
    }
}

/// カードの絵と「シェアする」。絵ができる前も同じ大きさにして、できたときにシートの高さを変えない。
private struct FirstVisitCardFrame: View {
    let rendered: RenderedShareCard?
    let openEditor: () -> Void

    /// プレビューの高さ。お祝いのシートが縦に伸びすぎないよう抑える。
    private static let previewHeight: CGFloat = 190

    var body: some View {
        VStack(spacing: 10) {
            Button(action: openEditor) {
                ShareCardPreview(rendered: rendered, size: RenderedFirstVisitCard.size)
            }
            .buttonStyle(.plain)
            .frame(height: Self.previewHeight)
            .accessibilityHint("写真や種類を変えられるシェア画面を開きます")
            Button {
                if let rendered { ShareCardActivity.present(rendered) }
            } label: {
                Label("シェアする", systemImage: "square.and.arrow.up")
                    .frame(maxWidth: .infinity)
            }
            .popSecondaryButton()
            .disabled(rendered == nil)
        }
    }
}

/// 初訪問のカードを集計・描画して見せる。
private struct RenderedFirstVisitCard: View {
    let subject: MunicipalityShareSubject
    /// プレビューを押したとき。シェア画面を開く。
    let openEditor: () -> Void

    @Environment(SilhouetteMapStore.self) private var environmentStore: SilhouetteMapStore?
    /// 集計に使う列だけ読む(`Municipality.summaryDescriptor`)。お祝いのシートが出る瞬間に固まらないように。
    @Query(Municipality.summaryDescriptor()) private var municipalities: [Municipality]
    @Query private var savedPlaces: [SavedPlace]
    @Query private var visitedPrefectures: [VisitedPrefecture]
    @State private var summaryStore = SavedPlacesStore()
    @State private var fallbackStore = SilhouetteMapStore()
    @State private var snapshotStore = ShareMapSnapshotStore()
    @State private var isMapLoaded = false
    @State private var isLocationMapLoaded = false
    @State private var rendered: RenderedShareCard?
    /// シェア画面で最後に選んだ箱の見た目・形の見せ方に合わせる(シェア画面を開いたときと同じカードにするため)。
    @AppStorage(ShareCardBoxStyle.storageKey) private var boxStyle: ShareCardBoxStyle = .defaultStyle
    @AppStorage(ShareCardShapeMode.storageKey) private var shapeMode: ShareCardShapeMode = .defaultMode
    @AppStorage(ShareCardInfoLine.storageKey) private var infoLine: ShareCardInfoLine = .defaultLine
    /// 年月日に載せるシェアする日。描き直しの鍵(`RenderKey.content`)に入るので、開いた時に1度だけ決める。
    @State private var shareDate = Date.now

    /// 写真はまだ無いので、その街の本物の地図を薄く敷き、下に記録の箱を載せる(シェア画面の写真なしの初訪問と同じ)。
    fileprivate static let size: ShareCardSize = .square

    private var store: SilhouetteMapStore { environmentStore ?? fallbackStore }
    private var snapshotKey: ShareMapSnapshotStore.Key {
        ShareMapSnapshotStore.Key(id: subject.target.snapshotID, box: ShareCardMapBox.box(for: .firstVisit, size: Self.size))
    }

    var body: some View {
        let summary = summaryStore.summary(municipalities: municipalities, savedPlaces: savedPlaces, visitedPrefectures: visitedPrefectures)
        let content = FirstVisitShareCardContent(
            municipalityName: subject.target.name, prefectureName: subject.target.prefectureName, progress: summary.progress,
            firstVisitDate: subject.firstVisitDate,
            prefectureProgress: summary.prefectures.first { $0.code == String(subject.target.code.prefix(2)) }?.progress,
            shareDate: shareDate, infoLine: infoLine
        )
        FirstVisitCardFrame(rendered: rendered, openEditor: openEditor)
        .task(id: subject.target) {
            await subject.target.loadMap(in: store)
            isMapLoaded = true
        }
        .task(id: shapeMode) {
            let place = subject.target.availableShapeMode(shapeMode)
            guard place.usesSurroundingMap else { return }
            await subject.target.loadLocationMap(for: place, in: store)
            isLocationMapLoaded = true
        }
        .task(id: isMapLoaded) {
            guard isMapLoaded, let map = subject.target.map(in: store) else { return }
            await snapshotStore.loadBackdropIfNeeded(for: snapshotKey, map: map)
        }
        // 地図ができたとき・本物の地図が届いたとき・数が変わったときに描き直す(シェア画面の初訪問と同じ描き方)。
        .task(id: RenderKey(
            content: content, isMapLoaded: isMapLoaded, hasBackdrop: snapshotStore.backdrop(for: snapshotKey) != nil,
            boxStyle: boxStyle, shapeMode: shapeMode, isLocationMapLoaded: isLocationMapLoaded
        )) {
            guard isMapLoaded else { return }
            let map = subject.target.map(in: store)
            let model = ShareCardModel(
                subject: .firstVisit(content, map: map, highlightedCodes: map.map(subject.target.highlightedCodes(in:)) ?? []),
                size: Self.size, backdrop: snapshotStore.backdrop(for: snapshotKey), boxStyle: boxStyle,
                locationShape: subject.target.locationShape(for: subject.target.availableShapeMode(shapeMode), in: store)
            )
            rendered = ShareCardRenderer.render(model)
        }
    }

    private struct RenderKey: Hashable {
        let content: FirstVisitShareCardContent
        let isMapLoaded: Bool
        let hasBackdrop: Bool
        let boxStyle: ShareCardBoxStyle
        let shapeMode: ShareCardShapeMode
        let isLocationMapLoaded: Bool
    }
}

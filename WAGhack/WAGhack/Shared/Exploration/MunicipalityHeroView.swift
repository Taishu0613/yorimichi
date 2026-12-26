import SwiftUI

/// 市区町村の詳細画面の先頭。街の写真と、「この街でできること」のスポットの写真を、画面の幅いっぱいのスライドで見せる。
/// 横スワイプで切り替えられ、触らなければ少しずつ次の写真へ進む。
/// 写真が1枚も無い(探している間・見つからなかった)ときは、形を大きく描く。
///
/// 写真の有無で高さを変えない。写真が後から届いても下のカードが押し下げられないよう、枠の高さを先に確保する。
struct MunicipalityHeroView: View {
    /// 見せる写真。先頭が街の写真で、スポットの写真は読み込めた順に増えていく。
    let photos: [CreditedPhoto]
    /// 市区町村の形。読み込み中・政令指定都市(境界データに市の形が無い)ではnil。
    let silhouette: SilhouetteMap?

    /// 下に重なる本文の面の高さ。ページ印とクレジットのボタンをその上に置く。
    let bottomInset: CGFloat

    /// 枠の高さ。ナビゲーションバーの下から始まり、標準の文字サイズでは名前とスポットまでが最初の画面に入る高さ。
    static let height: CGFloat = 286
    /// 次の写真へ進むまでの時間。
    private static let slideInterval: Duration = .seconds(5)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var isVoiceOverEnabled
    @State private var selectedID: CreditedPhoto.ID?
    /// 自動の切り替えで、先頭へ向かって戻っている途中か。
    @State private var slidesBackward = false
    @State private var isCreditPresented = false

    private var currentPhoto: CreditedPhoto? {
        photos.first { $0.id == selectedID } ?? photos.first
    }

    /// スライドの待ち時間を数え直すきっかけ。写真が変わる(スワイプを含む)たび、数え直す。
    private struct SlideTimerKey: Hashable {
        let photoID: CreditedPhoto.ID?
        let photoCount: Int
        let isPaused: Bool
    }

    var body: some View {
        Group {
            if let currentPhoto {
                // ページ式のTabViewは、iPadでシートの幅が変わっても写真の幅が古いままで、右端に隙間が残る。
                ScrollView(.horizontal) {
                    // 枚数は多くても十数枚なので先に並べておく。Lazyだと、切り替わる瞬間に隣の写真が空白から出る。
                    HStack(spacing: 0) {
                        ForEach(photos) { photo in
                            slide(photo)
                                .containerRelativeFrame(.horizontal)
                        }
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: $selectedID)
                .scrollIndicators(.hidden)
                .overlay(alignment: .bottom) {
                    if photos.count > 1 {
                        pageDots(current: currentPhoto.id)
                            .padding(.bottom, bottomInset + 14)
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    creditButton(for: currentPhoto.photo)
                        .padding(.leading, 14)
                        .padding(.bottom, bottomInset + 4)
                }
                .transition(.opacity)
                .task(id: SlideTimerKey(
                    photoID: currentPhoto.id,
                    photoCount: photos.count,
                    isPaused: reduceMotion || isVoiceOverEnabled || isCreditPresented
                )) {
                    await advanceAfterInterval()
                }
            } else {
                largeSilhouette
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.height)
        .background(Pop.themeTint)
        .clipped()
    }

    private func pageDots(current: CreditedPhoto.ID) -> some View {
        HStack(spacing: 7) {
            ForEach(photos) { photo in
                Circle()
                    .fill(.white.opacity(photo.id == current ? 1 : 0.5))
                    .frame(width: 7, height: 7)
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 2)
        .accessibilityHidden(true)
    }

    /// 写真1枚。fillで枠いっぱいに広げる。Color.clearに重ねるのは、写真の縦横比で枠の大きさが変わらないようにするため。
    private func slide(_ credited: CreditedPhoto) -> some View {
        Color.clear
            .overlay {
                AsyncImage(url: credited.photo.imageURL, transaction: Transaction(animation: .easeOut(duration: 0.3))) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                            .transition(.opacity)
                    default:
                        // 読み込み中・失敗は、写真の代わりに形を描く(読み込みの表示を出し続けない)。
                        largeSilhouette
                    }
                }
            }
            .clipped()
            .contentShape(Rectangle())
            .accessibilityElement()
            .accessibilityLabel("写真: \(credited.label)")
    }

    /// 触らなければ次の写真へ進む。動きを減らす設定・VoiceOver・クレジットを見ている間は止める。
    private func advanceAfterInterval() async {
        guard photos.count > 1, !reduceMotion, !isVoiceOverEnabled, !isCreditPresented else { return }
        do {
            try await Task.sleep(for: Self.slideInterval)
        } catch {
            // 写真が変わった・画面を閉じたときのキャンセルなので、進めない。
            return
        }
        let currentIndex = photos.firstIndex { $0.id == currentPhoto?.id } ?? 0
        // 端まで来たら1枚ずつ戻る。先頭へ一気に戻すと、途中の写真がすべて流れて見える。
        if currentIndex == photos.count - 1 {
            slidesBackward = true
        } else if currentIndex == 0 {
            slidesBackward = false
        }
        withAnimation(.easeInOut(duration: 0.4)) {
            selectedID = photos[currentIndex + (slidesBackward ? -1 : 1)].id
        }
    }

    /// 写真が無いときの大きな形。地図の訪問済みの市区町村と同じテーマ色の塗りと縁取りに、ずらした影を付ける。
    @ViewBuilder
    private var largeSilhouette: some View {
        if let silhouette {
            silhouetteShape(silhouette, lineWidth: 2.5, shadowOffset: 4)
                // バーと、下に重なる本文の面を避けて置く。
                .padding(.top, 72)
                .padding(.bottom, bottomInset + 22)
                .padding(.horizontal, 60)
                .accessibilityHidden(true)
                .transition(.scale(scale: 0.9).combined(with: .opacity))
        } else {
            // 政令指定都市は境界データに市の形がない。空白にせず、街の印を置く。
            Image(systemName: "building.2.fill")
                .font(.system(size: 64, weight: .bold))
                .foregroundStyle(Pop.theme.opacity(0.45))
                .padding(.bottom, bottomInset)
                .accessibilityHidden(true)
        }
    }

    private func silhouetteShape(_ silhouette: SilhouetteMap, lineWidth: CGFloat, shadowOffset: CGFloat) -> some View {
        let shape = SilhouetteShape(rings: silhouette.areas.flatMap(\.rings), aspectRatio: silhouette.aspectRatio)
        return ZStack {
            shape.fill(Pop.shadow, style: FillStyle(eoFill: true))
                .offset(x: shadowOffset, y: shadowOffset)
            // 白い紙の上で地図と同じ見え方になるよう、塗りは不透明な薄い色にしてから縁取る。
            shape.fill(Pop.card, style: FillStyle(eoFill: true))
            shape.stroke(Pop.theme, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
        }
    }

    private func creditButton(for photo: WikimediaPhoto) -> some View {
        Button("写真情報", systemImage: "info") {
            isCreditPresented = true
        }
        .labelStyle(.iconOnly)
        .font(.footnote.weight(.bold))
        .foregroundStyle(Pop.ink)
        .frame(width: 32, height: 32)
        .contentShape(Circle())
        .glassEffect(.regular, in: Circle())
        .popover(isPresented: $isCreditPresented) {
            PhotoCreditView(photo: photo)
                .padding(16)
                .frame(minWidth: 260, idealWidth: 300)
                .presentationCompactAdaptation(.popover)
        }
    }
}

/// 写真1枚のクレジット(作者・ライセンス・出典)。Wikimediaの利用条件に沿って、写真の近くとページ下部の一覧から確かめられるようにする。
struct PhotoCreditView: View {
    let photo: WikimediaPhoto

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let author = photo.attribution.author {
                LabeledContent("作者", value: author)
            }
            LabeledContent("ライセンス") {
                if let licenseURL = photo.attribution.licenseURL {
                    Link(photo.attribution.licenseName, destination: licenseURL)
                } else {
                    Text(photo.attribution.licenseName)
                }
            }
            Link(destination: photo.attribution.filePageURL) {
                Label("出典(Wikimedia)を見る", systemImage: "arrow.up.right.square")
            }
        }
        .font(.footnote)
        .foregroundStyle(Pop.ink)
        .tint(Pop.theme)
    }
}

/// クレジットの一覧の1件。どの写真のクレジットかが分かるよう見出しを付ける。
struct CreditedPhoto: Identifiable {
    let label: String
    let photo: WikimediaPhoto

    var id: String { photo.id }
}

/// ページ下部の、表示している写真すべてのクレジット。
struct PhotoCreditsCard: View {
    let photos: [CreditedPhoto]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("写真について", systemImage: "camera.fill")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Pop.ink)
            ForEach(photos) { credited in
                VStack(alignment: .leading, spacing: 4) {
                    Text(credited.label)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Pop.ink)
                    PhotoCreditView(photo: credited.photo)
                }
                if credited.id != photos.last?.id {
                    Divider()
                }
            }
            Text("写真はWikipedia・Wikimedia Commonsから表示しています。")
                .font(.caption)
                .foregroundStyle(Pop.muted)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .popCard(shadowOffset: 0)
        .accessibilityElement(children: .contain)
    }
}

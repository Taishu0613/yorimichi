import SwiftUI

/// 「この街でできること」。AIが総合評価したマスタのみどころを、行動の言葉と一緒に順位の順に並べる。
/// 最初は写真の大きいカードを横に並べ、「すべて見る」でおすすめの理由も添えた縦の一覧にする。
struct YorimichiSpotSection: View {
    let state: MunicipalityDetailViewModel.SpotState
    let visibleSpots: [YorimichiSpot]
    let photos: [YorimichiSpot.ID: WikimediaPhoto]
    /// マップアプリで検索するときに名前へ添える地名。
    let areaName: String
    /// 画面の左右の余白。横に並べたカードは、この分だけ外へ広げて画面の端まで流す。
    let sideInset: CGFloat
    @Binding var isShowingAll: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) { heading; Spacer(minLength: 8); toggle }
                VStack(alignment: .leading, spacing: 4) { heading; toggle }
            }
            switch state {
            case .loading:
                // マスタを読む一瞬だけ、カードの分の場所を確保する。
                YorimichiSpotCard(spot: Self.placeholderSpot, photo: nil)
                    .redacted(reason: .placeholder)
                    .accessibilityHidden(true)
            case .loaded(let spots) where spots.isEmpty:
                Text("この街のスポットを見つけられませんでした")
                    .font(.subheadline)
                    .foregroundStyle(Pop.muted)
            case .loaded:
                if isShowingAll {
                    ForEach(visibleSpots) { spot in
                        SpotMapButton(spot: spot, areaName: areaName) {
                            YorimichiSpotRow(spot: spot, photo: photos[spot.id])
                        }
                    }
                } else {
                    carousel
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var heading: some View {
        MarkerHeading("この街でできること", size: 20, marker: Pop.themeSoft)
    }

    @ViewBuilder
    private var toggle: some View {
        if case .loaded(let spots) = state, spots.count > 1 {
            Button {
                withAnimation(.snappy(duration: 0.25)) { isShowingAll.toggle() }
            } label: {
                Text(isShowingAll ? "閉じる" : "すべて見る(\(spots.count))")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(Pop.theme)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
    }

    private var carousel: some View {
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: 13) {
                ForEach(visibleSpots) { spot in
                    SpotMapButton(spot: spot, areaName: areaName) {
                        YorimichiSpotCard(spot: spot, photo: photos[spot.id])
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, sideInset, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        // カードのずらした影を枠で切らない。
        .scrollClipDisabled()
        .padding(.horizontal, -sideInset)
        .padding(.bottom, 4)
    }

    private static let placeholderSpot = YorimichiSpot(
        rank: 0, name: "みどころを読み込んでいます", experience: .landmark, action: nil, reason: "みどころを読み込んでいます"
    )
}

/// 押すと、AppleマップかGoogleマップを選んでスポットを開く。
private struct SpotMapButton<Content: View>: View {
    let spot: YorimichiSpot
    let areaName: String
    @ViewBuilder let content: Content

    @State private var isMapChoicePresented = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button {
            isMapChoicePresented = true
        } label: {
            content
        }
        .buttonStyle(.plain)
        .accessibilityHint("マップアプリでこの場所を開きます")
        .confirmationDialog(spot.name, isPresented: $isMapChoicePresented, titleVisibility: .visible) {
            Button("Appleマップで開く") {
                openURL(SpotMapLauncher.appleMapsURL(for: spot, in: areaName))
            }
            Button("Googleマップで開く") {
                openURL(SpotMapLauncher.googleMapsURL(for: spot, in: areaName))
            }
        }
    }
}

/// 横に並べるスポットのカード。写真が無ければカテゴリのアイコンの面にする。
struct YorimichiSpotCard: View {
    let spot: YorimichiSpot
    let photo: WikimediaPhoto?

    @ScaledMetric(relativeTo: .body) private var width: CGFloat = 182

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SpotPhoto(spot: spot, photo: photo, symbolFont: .largeTitle)
                .frame(height: 104)
                .clipped()
            VStack(alignment: .leading, spacing: 2) {
                // 行動の言葉を決められない施設は、無理に体験を言い切らず施設名を主にする。
                Text(spot.displayAction ?? spot.name)
                    .font(.subheadline.weight(.heavy))
                    .foregroundStyle(Pop.ink)
                    .lineLimit(2)
                Text(spot.displayAction == nil ? spot.experience.categoryLabel : spot.name)
                    .font(.caption)
                    .foregroundStyle(Pop.muted)
                    .lineLimit(2)
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
        .frame(width: min(width, 280), alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .topLeading)
        .clipShape(RoundedRectangle(cornerRadius: Pop.cornerRadius, style: .continuous))
        .popCard()
        .contentShape(RoundedRectangle(cornerRadius: Pop.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// 「すべて見る」の行。左に写真、中央に行動の言葉・施設名・おすすめの理由、右に地図の印。
struct YorimichiSpotRow: View {
    let spot: YorimichiSpot
    let photo: WikimediaPhoto?

    @ScaledMetric(relativeTo: .body) private var thumbnailSize: CGFloat = 64

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return HStack(spacing: 12) {
            SpotPhoto(spot: spot, photo: photo, symbolFont: .title3)
                .frame(width: thumbnailSize, height: thumbnailSize)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                // 行動の言葉を決められない施設は、無理に体験を言い切らず施設名を主にする。
                if let action = spot.displayAction {
                    Text(action)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Pop.ink)
                    Text(spot.name)
                        .font(.subheadline)
                        .foregroundStyle(Pop.ink)
                } else {
                    Text(spot.name)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Pop.ink)
                }
                Text(spot.reason ?? spot.experience.categoryLabel)
                    .font(.caption)
                    .foregroundStyle(Pop.muted)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "map.fill")
                .font(.subheadline)
                .foregroundStyle(Pop.theme)
                .accessibilityHidden(true)
        }
        .padding(10)
        .background(Pop.card, in: shape)
        .overlay(shape.stroke(Pop.border, lineWidth: 1))
        .contentShape(shape)
        .accessibilityElement(children: .combine)
    }
}

/// スポットの写真。枠の大きさは呼び出し側で固定し、読み込みの前後で高さを変えない。
private struct SpotPhoto: View {
    let spot: YorimichiSpot
    let photo: WikimediaPhoto?
    let symbolFont: Font

    var body: some View {
        Color.clear
            .overlay {
                Image(systemName: spot.experience.systemImage)
                    .font(symbolFont.weight(.bold))
                    .foregroundStyle(Pop.theme)
            }
            .overlay {
                if let photo {
                    AsyncImage(url: photo.imageURL, transaction: Transaction(animation: .easeOut(duration: 0.3))) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                                .transition(.opacity)
                        } else {
                            // 読み込み中・失敗はアイコンのまま見せる。
                            Color.clear
                        }
                    }
                }
            }
            .background(Pop.themeTint)
            .accessibilityHidden(true)
    }
}

/// スポットを開くマップアプリのURL。アプリ内の地図・訪問の記録には触れない。
/// マスタに座標を持たないので、どちらも「名前＋地名」で検索させる。
nonisolated enum SpotMapLauncher {
    /// Appleマップのリンク。iPhoneではマップアプリで開く。
    static func appleMapsURL(for spot: YorimichiSpot, in areaName: String) -> URL {
        url("https://maps.apple.com/", queryItems: [URLQueryItem(name: "q", value: query(for: spot, in: areaName))])
    }

    /// GoogleマップのURL(公式の Maps URLs)。Googleマップのアプリがあればアプリで、無ければブラウザで開く。
    static func googleMapsURL(for spot: YorimichiSpot, in areaName: String) -> URL {
        url("https://www.google.com/maps/search/", queryItems: [
            URLQueryItem(name: "api", value: "1"),
            URLQueryItem(name: "query", value: query(for: spot, in: areaName)),
        ])
    }

    private static func query(for spot: YorimichiSpot, in areaName: String) -> String {
        "\(spot.name) \(areaName)"
    }

    private static func url(_ base: String, queryItems: [URLQueryItem]) -> URL {
        var components = URLComponents(string: base)!
        components.queryItems = queryItems
        return components.url!
    }
}

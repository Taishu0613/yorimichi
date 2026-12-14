import Testing
import UIKit
@testable import WAGhack

/// 1.8.0 (25): シェアの背景に写真・動画を4つまで敷き、位置を1つずつ持つ。
@MainActor
struct ShareBackgroundSetTests {
    private static func photos(_ count: Int) -> [ShareBackgroundItem.Media] {
        (0..<count).map { _ in .photo(UIImage()) }
    }

    @Test func 選べるのは4つまでで選んだ順に並び最初のものを見る() {
        var set = ShareBackgroundSet()
        set.replace(with: Self.photos(5), initialPosition: .initial)
        #expect(set.items.count == ShareBackgroundSet.maximumCount)
        #expect(set.currentID == set.items.first?.id)
        #expect(set.isMultiple)
    }

    @Test func 位置は見ているものだけを動かし内容を変えたら全部戻す() {
        var set = ShareBackgroundSet()
        set.replace(with: Self.photos(2), initialPosition: .initial)
        set.currentID = set.items[1].id
        set.currentPosition = ShareCardPosition.initial.placed(at: .top)
        #expect(set.items[0].position.placement == ShareCardPlacement.defaultPlacement)
        #expect(set.items[1].position.placement == .top)
        set.resetPositions(to: .initial)
        #expect(set.items.allSatisfy { $0.position == .initial })
    }

    @Test func 写真1つを別の写真1つに変えたら動かした位置を残す() {
        var set = ShareBackgroundSet()
        set.replace(with: Self.photos(1), initialPosition: .initial)
        set.currentPosition = ShareCardPosition.initial.placed(at: .top)
        set.replace(with: Self.photos(1), initialPosition: .initial)
        #expect(set.current?.position.placement == .top)
        set.replace(with: Self.photos(2), initialPosition: .initial)
        #expect(set.items.allSatisfy { $0.position == .initial })
    }

    // MARK: - 写真ごとのカスタム(1.8.1 (5))

    private static func setting(_ name: String, showsDetail: Bool = true) -> ShareCardCustomSpotSetting {
        ShareCardCustomSpotSetting(spot: ShareCardCustomSpot(name: name, detail: ""), showsDetail: showsDetail)
    }

    @Test func カスタムは2枚目以降も1枚目を引き継ぎ書き換えた写真だけが自分のものを持つ() {
        var set = ShareBackgroundSet()
        set.replace(with: Self.photos(3), initialPosition: .initial)
        let ids = set.items.map(\.id)
        let first = Self.setting("大須")
        #expect(ids.allSatisfy { set.customSpot(of: $0, first: first) == first })
        #expect(set.followsFirstCustomSpot(ids[1]) && set.followsFirstCustomSpot(ids[2]))

        // 2枚目だけ書き換える。3枚目は1枚目のまま。
        set.setCustomSpot(Self.setting("熱田", showsDetail: false), of: ids[1])
        #expect(set.customSpot(of: ids[1], first: first) == Self.setting("熱田", showsDetail: false))
        #expect(!set.followsFirstCustomSpot(ids[1]))
        #expect(set.customSpot(of: ids[2], first: first) == first)

        // 1枚目を変えると、書き換えていない3枚目だけがついてくる。
        let changed = Self.setting("名古屋城")
        #expect(set.customSpot(of: ids[0], first: changed) == changed)
        #expect(set.customSpot(of: ids[1], first: changed) == Self.setting("熱田", showsDetail: false))
        #expect(set.customSpot(of: ids[2], first: changed) == changed)

        // 「1枚目に合わせる」で引き継ぎに戻る。
        set.followFirstCustomSpot(of: ids[1])
        #expect(set.followsFirstCustomSpot(ids[1]))
        #expect(set.customSpot(of: ids[1], first: changed) == changed)
    }

    @Test func 最初の写真のカスタムはここに持たず選び直したら写真ごとのものを捨てる() {
        var set = ShareBackgroundSet()
        set.replace(with: Self.photos(2), initialPosition: .initial)
        let first = Self.setting("大須")
        // 1枚目は呼び出し側の保存に書くので、ここでは書き換わらない。
        set.setCustomSpot(Self.setting("熱田"), of: set.items[0].id)
        #expect(set.customSpot(of: set.items[0].id, first: first) == first)
        #expect(!set.followsFirstCustomSpot(set.items[0].id))

        set.setCustomSpot(Self.setting("熱田"), of: set.items[1].id)
        set.replace(with: Self.photos(2), initialPosition: .initial)
        #expect(set.items.allSatisfy { set.customSpot(of: $0.id, first: first) == first })
    }
}

@MainActor
struct SharePhotoDecodeTests {
    let card = CGSize(width: 1080, height: 1920)

    @Test func パノラマを制限して通常の写真は必要な解像度を維持する() {
        #expect(ShareCardPhotoLoader.maximumDimension(size: CGSize(width: 30_000, height: 900), cardSize: card) == 3_840)
        #expect(ShareCardPhotoLoader.maximumDimension(size: CGSize(width: 4_000, height: 3_000), cardSize: card) == 2_560)
        #expect(ShareCardPhotoLoader.maximumDimension(size: CGSize(width: 320, height: 200), cardSize: card) == 320)
    }

    @Test func 横長の実画像を縮小して読み込む() async throws {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let size = CGSize(width: 8_000, height: 100)
        let data = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            context.fill(CGRect(origin: .zero, size: size))
        }
        let thumbnail = try await ShareCardPhotoLoader.decode(data, cardSize: card)
        #expect(thumbnail.width <= 3_840)
        #expect(thumbnail.height > 0)
    }

    @Test func 壊れた画像は読み込み失敗として扱う() async {
        await #expect(throws: ShareCardPhotoLoader.LoadError.self) {
            _ = try await ShareCardPhotoLoader.decode(Data([0, 1]), cardSize: card)
        }
    }
}

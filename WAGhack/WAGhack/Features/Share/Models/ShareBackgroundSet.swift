import UIKit

/// シェアのカードの背景に敷く写真か動画の1つ(1.8.0 (25))。
///
/// ポリゴンとテキストの位置(`position`)は1つずつ持つ。写真ごとに空いている所が違うので、
/// それぞれの写真に合う所へ動かせるようにする(シェアするタイプ・レイアウトなどの選択は全部で同じ)。
struct ShareBackgroundItem: Identifiable {
    enum Media {
        case photo(UIImage)
        /// `poster`は、見ていないページに出す動画の1コマ目(プレビュー用。作れなければnilで黒い地)。
        case video(ShareVideoClip, poster: UIImage?)
    }

    let id: UUID
    var media: Media
    var position: ShareCardPosition

    init(id: UUID = UUID(), media: Media, position: ShareCardPosition) {
        self.id = id
        self.media = media
        self.position = position
    }

    var photo: UIImage? {
        if case .photo(let image) = media { return image }
        return nil
    }

    var video: ShareVideoClip? {
        if case .video(let clip, _) = media { return clip }
        return nil
    }

    var poster: UIImage? {
        if case .video(_, let poster) = media { return poster }
        return nil
    }
}

/// シェア画面の背景(写真・動画)の並びと、今プレビューで見ているもの(1.8.0 (25))。
///
/// 1.8.0 (24)までは写真か動画を1つだけ敷けた。(25)から写真ライブラリで4つまで選べ、選んだ順に並べて
/// プレビューを左右にめくって切り替える。シェアするとまとめて書き出す(`ShareBatchExportController`)。
/// 1つだけのときは(24)までと同じ画面・同じシェアのしかた。
struct ShareBackgroundSet {
    /// 一度に選べる数。「4つぐらいまで同時にできると嬉しい」との声から。動画を4つ選んでも、書き出しは1つずつなのでメモリは増えない。
    static let maximumCount = 4

    private(set) var items: [ShareBackgroundItem] = []
    /// 今プレビューで見ているもの。並びを変えたら最初に戻す。
    var currentID: UUID?

    init(items: [ShareBackgroundItem] = []) {
        self.items = Array(items.prefix(Self.maximumCount))
        currentID = self.items.first?.id
    }

    var isEmpty: Bool { items.isEmpty }
    /// 2つ以上を敷いていて、プレビューをめくり、まとめて書き出すか。
    var isMultiple: Bool { items.count > 1 }
    var hasVideo: Bool { items.contains { $0.video != nil } }

    var currentIndex: Int? {
        guard let currentID else { return nil }
        return items.firstIndex { $0.id == currentID }
    }

    var current: ShareBackgroundItem? {
        currentIndex.map { items[$0] }
    }

    /// 今見ているものの位置。見ているものが無ければ何もしない。
    var currentPosition: ShareCardPosition? {
        get { current?.position }
        set {
            guard let newValue, let index = currentIndex else { return }
            items[index].position = newValue
        }
    }

    /// 今見ている動画の使う範囲(30秒より長い動画のスライダー)を変える。
    mutating func setCurrentClip(_ clip: ShareVideoClip) {
        guard let index = currentIndex, case .video(_, let poster) = items[index].media else { return }
        items[index].media = .video(clip, poster: poster)
    }

    func position(of id: UUID) -> ShareCardPosition? {
        items.first { $0.id == id }?.position
    }

    mutating func setPosition(_ position: ShareCardPosition, of id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].position = position
    }

    /// 選び直した写真・動画に置き換える。多すぎる分は捨て、見ているものを最初に戻す。位置はどれも`initialPosition`から。
    ///
    /// 1つの写真を別の1つの写真に変えたときだけ、動かした位置をそのまま使う((24)までと同じ。写真を変えても位置は戻さなかった)。
    mutating func replace(with media: [ShareBackgroundItem.Media], initialPosition: ShareCardPosition) {
        var position = initialPosition
        if media.count == 1, items.count == 1, let previous = items.first, previous.photo != nil, case .photo = media[0] {
            position = previous.position
        }
        self = ShareBackgroundSet(items: media.prefix(Self.maximumCount).map { ShareBackgroundItem(media: $0, position: position) })
    }

    /// どれも初めの位置に戻す(内容・範囲・レイアウトを変えたとき。動かした位置はそのカードのためのものなので)。
    mutating func resetPositions(to position: ShareCardPosition) {
        for index in items.indices {
            items[index].position = position
        }
    }

    mutating func removeAll() {
        self = ShareBackgroundSet()
    }
}

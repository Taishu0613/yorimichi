import Foundation
import Testing
@testable import WAGhack

struct TownSpotPhotosTests {
    @Test func 上から3件の写真を順位の順に使う() async {
        let photos = await TownSpotPhotos.photos(for: ["清水寺", "祇園", "八坂神社", "三年坂"]) { name in
            // 上位ほど遅く届いても、並びは順位のままにする。
            if name == "清水寺" { try? await Task.sleep(for: .milliseconds(50)) }
            return Self.photo(name)
        }
        #expect(photos.map(\.fileTitle) == ["清水寺", "祇園", "八坂神社"])
    }

    @Test func 写真の無いスポットと同じ写真は飛ばして次の順位で埋める() async {
        let photos = await TownSpotPhotos.photos(for: ["A", "B", "C", "D", "E"]) { name in
            switch name {
            case "B": nil
            case "C": Self.photo("A")
            default: Self.photo(name)
            }
        }
        #expect(photos.map(\.fileTitle) == ["A", "D", "E"])
    }

    @Test func 探すのは上位6件まで() async {
        let photos = await TownSpotPhotos.photos(for: (1...8).map(String.init)) { name in
            Int(name)! >= 6 ? Self.photo(name) : nil
        }
        #expect(photos.map(\.fileTitle) == ["6"])
    }

    @Test func 足りない分は景色で埋め番号だけが違う写真は1枚にする() {
        let scenery = ["Cape HDR1.jpg", "Cape HDR2.jpg", "道の駅.jpg", "Harbor.jpg", "Village.jpg"].map { Self.photo($0) }
        let filled = TownSpotPhotos.filled([Self.photo("道の駅.jpg")], with: scenery)
        #expect(filled.map(\.fileTitle) == ["道の駅.jpg", "Cape HDR1.jpg", "Harbor.jpg"])
    }

    // 写真を探す処理は@Sendableの閉包から呼ぶので、メインアクターに縛らない。
    private nonisolated static func photo(_ title: String) -> WikimediaPhoto {
        let url = URL(string: "https://example.com/photo.jpg")!
        return WikimediaPhoto(
            fileTitle: title, imageURL: url, width: 1200, height: 800,
            attribution: PhotoAttribution(author: nil, licenseName: "CC0", licenseURL: nil, filePageURL: url)
        )
    }
}

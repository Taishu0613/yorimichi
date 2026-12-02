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
}

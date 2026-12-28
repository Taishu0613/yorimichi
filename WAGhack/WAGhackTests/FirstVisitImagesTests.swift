import Foundation
import Testing
@testable import WAGhack

@MainActor
struct FirstVisitImagesTests {
    @Test func 別の地域に移った時点で前の写真は表示しない() {
        var images = FirstVisitImages()
        let request = images.begin(for: "北海道")
        let photo = URL(fileURLWithPath: "/sample.jpg")
        images.finish([photo], request: request)
        #expect(images.visibleURLs(for: "北海道") == [photo])
        #expect(images.visibleURLs(for: "青森県").isEmpty)
        #expect(images.visibleURLs(for: nil).isEmpty)
    }

    @Test func 写真を探している間だけ枠を見せる() {
        var images = FirstVisitImages()
        #expect(images.isPending(for: "13101"))
        #expect(!images.isPending(for: nil))
        let request = images.begin(for: "13101")
        #expect(images.isPending(for: "13101"))
        images.finish([], request: request)
        #expect(!images.isPending(for: "13101"))
        #expect(images.isPending(for: "13102"))
    }

    @Test func 同じ自治体に戻った後で最初の取得が終わっても最新の写真を残す() {
        var images = FirstVisitImages()
        let old = images.begin(for: "13101")
        _ = images.begin(for: "13102")
        let latest = images.begin(for: "13101")
        let photo = URL(fileURLWithPath: "/new.jpg")
        images.finish([photo], request: latest)
        images.finish([], request: old)
        #expect(images.visibleURLs(for: "13101") == [photo])
    }

    @Test func 画面を閉じてキャンセルされた取得結果は反映しない() async {
        let result = await Task { @MainActor in
            var images = FirstVisitImages()
            let request = images.begin(for: "13101")
            withUnsafeCurrentTask { $0?.cancel() }
            images.finish([URL(fileURLWithPath: "/sample.jpg")], request: request)
            return images.visibleURLs(for: "13101")
        }.value
        #expect(result.isEmpty)
    }
}

import LinkPresentation
import UIKit
import UniformTypeIdentifiers
import os

/// シェアし終えた回数(「旅のおすそわけ」のバッジに使う)。訪問記録とは別に、端末のUserDefaultsに数だけを持つ。
///
/// 数えるのは共有シートで共有・保存を終えたときだけ(`completed == true`)。シートを開いて閉じただけでは数えない。
/// 1.8.0 (6)で足したので、それまでのシェアは数えていない(全員0から始まる)。
nonisolated enum ShareCompletionCounter {
    /// 値は`MapScreen`が`@AppStorage`で読み、変わったらバッジを評価し直す。変えると今までの回数が読めなくなる。
    static let storageKey = "share.completedCount"

    /// 共有シートを閉じたときに呼ぶ。終えたときだけ1つ増やす。
    static func recordShareSheetResult(completed: Bool, in userDefaults: UserDefaults = .standard) {
        guard completed else { return }
        userDefaults.set(userDefaults.integer(forKey: storageKey) + 1, forKey: storageKey)
    }
}

/// シェアのカード(画像・動画)を共有シート(`UIActivityViewController`)で開く。
///
/// SwiftUIの`ShareLink`では共有を終えたか(キャンセルしたか)が分からず、シェアの回数を数えられないため、
/// UIKitの共有シートを使う(1.8.0 (6))。画像と一緒に共有する文(ハッシュタグとApp StoreのURL)を渡す。
///
/// 共有シートの上部の見出しは、どの共有でも短い題(「よりみち｜渋谷区」、`ShareCardSubject.shareTitle`)とカードの縮小にする(1.8.1 (4))。
/// 題を渡さないと、iOSが一緒に渡した文(長いスポット名を含む1行目)を見出しに出し、「…」で切れて見えるため。
enum ShareCardActivity {
    private static let logger = Logger(subsystem: "com.wakasugi.yorimichi", category: "ShareActivity")

    static func present(_ card: RenderedShareCard) {
        present(activityItems: [ShareCardItemSource(image: card.image, title: card.title), card.message])
    }

    /// ステッカーを重ねて書き出した動画(1.8.0 (14))。ファイルのURLを渡すと、共有シートに「ビデオを保存」も出る。
    /// 終えたら画像と同じくシェアの回数に数える。見出しの縮小には動画に重ねたステッカー(`icon`)を使う。
    static func present(videoAt url: URL, message: String, title: String, icon: UIImage?) {
        present(activityItems: [ShareCardItemSource(videoAt: url, title: title, icon: icon), message])
    }

    /// まとめて書き出した写真・動画(1.8.0 (25))。共有シートは1つにして、写真は画像、動画はファイルのURLで渡す
    /// (「写真に保存」でまとめて保存できる)。終えたら1回のシェアとして数える。
    /// 見出しは1枚目に付ける(「よりみち｜渋谷区・4点」と1枚目の縮小)。
    static func present(files: [ShareExportedFile], message: String, title: String) {
        let headerTitle = files.count > 1 ? "\(title)・\(files.count)点" : title
        let items: [Any] = files.enumerated().map { index, file -> Any in
            switch file {
            case .image(let image):
                index == 0 ? ShareCardItemSource(image: image, title: headerTitle) : image
            case .video(let url):
                index == 0 ? ShareCardItemSource(videoAt: url, title: headerTitle, icon: nil) : url
            }
        }
        present(activityItems: items + [message])
    }

    private static func present(activityItems: [Any]) {
        guard let presenter = topViewController() else {
            logger.error("共有シートを出す画面が見つかりませんでした")
            return
        }
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        controller.completionWithItemsHandler = { _, completed, _, error in
            if let error {
                logger.error("共有を終えられませんでした: \(String(describing: error), privacy: .public)")
            }
            ShareCompletionCounter.recordShareSheetResult(completed: completed)
        }
        // iPadでは吹き出しで出すので、画面の下の真ん中(シェアするボタンのあたり)から出す。
        if let popover = controller.popoverPresentationController {
            popover.sourceView = presenter.view
            popover.sourceRect = CGRect(x: presenter.view.bounds.midX, y: presenter.view.bounds.maxY - 80, width: 1, height: 1)
        }
        presenter.present(controller, animated: true)
    }

    /// いちばん手前の画面(シェア画面のシートの上でも出せるよう、表示中のものをたどる)。
    private static func topViewController() -> UIViewController? {
        let window = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController, !presented.isBeingDismissed {
            top = presented
        }
        return top
    }
}

/// 共有シートに渡す画像・動画に、見出し(短い題とカードの縮小)を付ける。
private final class ShareCardItemSource: NSObject, UIActivityItemSource {
    private let item: Any
    private let typeIdentifier: String
    private let title: String
    private let icon: UIImage?

    init(image: UIImage, title: String) {
        self.item = image
        self.typeIdentifier = UTType.image.identifier
        self.title = title
        self.icon = image
    }

    init(videoAt url: URL, title: String, icon: UIImage?) {
        self.item = url
        self.typeIdentifier = (UTType(filenameExtension: url.pathExtension) ?? .movie).identifier
        self.title = title
        self.icon = icon
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        item
    }

    func activityViewController(_ activityViewController: UIActivityViewController, itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        item
    }

    func activityViewController(_ activityViewController: UIActivityViewController, dataTypeIdentifierForActivityType activityType: UIActivity.ActivityType?) -> String {
        typeIdentifier
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        if let icon {
            metadata.imageProvider = NSItemProvider(object: icon)
        }
        return metadata
    }
}

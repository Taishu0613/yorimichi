import SwiftUI

/// カードの名前・小さな行を「…」で切らずに入れる(1.8.1 (4))。
///
/// 「テロップが…って省略表示されるのは意味がない」との声から、`.lineLimit(1).minimumScaleFactor(_:)`(縮めきっても入らないと
/// 末尾が「…」になる)をやめ、次の順で必ず全文を出す。
/// 1. 元の大きさで1行に入るなら、そのまま1行。
/// 2. 入らなければ、字を少しずつ小さくして1行(`scales`、いちばん小さくて元の70%)。名前は1行で読めるのがいちばんなので、折り返す前に縮める。
/// 3. 70%でも入らなければ、70%の大きさで折り返す(箱・まとまりが縦に伸びる)。
///
/// `content`は倍率を受け取り、その大きさの字を返す。`content`の中で`lineLimit`を付けないこと(ここで1行・折り返しを決めるため)。
/// どれにするかは`ViewThatFits`が横幅で選ぶ(1・2は1行の本来の幅が入るものだけが選ばれるので、切れることはない)。
/// 1つの`Text`でない並び(小さい箱の見出しの1行など)は、`ShareCardTextFit.scales`を使って同じ順を組む。
struct ShareCardFittingText<Content: View>: View {
    @ViewBuilder let content: (CGFloat) -> Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            ForEach(ShareCardTextFit.scales, id: \.self) { scale in
                // 1行の本来の幅で描く(親の並びが少し狭く割り当てても「…」にならないよう)。
                // `ViewThatFits`は本来の幅が入るものだけを選ぶので、はみ出すことはない。
                content(scale)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            content(ShareCardTextFit.minimumScale)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// 「…」で切らずに入れるときの字の倍率(1.8.1 (4))。
enum ShareCardTextFit {
    /// 1行で試す倍率(大きい順)。最後の値(`minimumScale`)で折り返す。
    static let scales: [CGFloat] = [1, 0.9, 0.8, 0.7]
    /// 読める大きさとして下回らない倍率(元の70%)。
    static var minimumScale: CGFloat { scales.last ?? 1 }
}

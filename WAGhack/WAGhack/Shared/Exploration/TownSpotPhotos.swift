/// 街を記録するときの画面に並べる、その街らしい写真の選び方。
///
/// 「この街でできること」の上位の写真を順位の順に使う。写真が見つからないスポットは飛ばし、次の順位で埋める。
/// 記事に載っている写真を先頭から使う方法は、ファイル名の順で返ってくるため街と関係の薄い写真が選ばれやすく、やめた。
nonisolated enum TownSpotPhotos {
    static let count = 3
    /// 写真を探すスポットの上限。写真の少ない街で、問い合わせと待ち時間が増え続けないようにする。
    static let searchLimit = 6

    /// `photo`でスポット1件の写真を探す。3件ずつ同時に探すので、上位3件に写真があれば1巡で終わる。
    static func photos(
        for spotNames: [String],
        photo: @escaping @Sendable (String) async -> WikimediaPhoto?
    ) async -> [WikimediaPhoto] {
        var found: [WikimediaPhoto] = []
        var remaining = spotNames.prefix(searchLimit)
        while found.count < count, !remaining.isEmpty, !Task.isCancelled {
            let batch = Array(remaining.prefix(count))
            remaining = remaining.dropFirst(batch.count)
            let results = await withTaskGroup(of: (Int, WikimediaPhoto?).self) { group in
                for (index, name) in batch.enumerated() {
                    group.addTask { (index, await photo(name)) }
                }
                var results = [WikimediaPhoto?](repeating: nil, count: batch.count)
                for await (index, result) in group { results[index] = result }
                return results
            }
            // 近くのスポット同士で同じ写真になることがあるので、1回だけ使う。
            for case let result? in results where !found.contains(where: { $0.id == result.id }) {
                found.append(result)
            }
        }
        return Array(found.prefix(count))
    }

    /// 足りない枚数を街の景色の写真で埋める。「HDR1」「HDR2」のように番号だけが違う写真は、ほぼ同じ景色なので1枚だけ使う。
    static func filled(_ photos: [WikimediaPhoto], with scenery: [WikimediaPhoto]) -> [WikimediaPhoto] {
        var result = photos
        for candidate in scenery where result.count < count {
            guard !result.contains(where: { seriesName(of: $0) == seriesName(of: candidate) }) else { continue }
            result.append(candidate)
        }
        return result
    }

    private static func seriesName(of photo: WikimediaPhoto) -> String {
        photo.fileTitle.filter(\.isLetter).lowercased()
    }
}

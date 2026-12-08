import MapKit

/// 区域へ寄せる移動(`MapScreen.requestAreaFocus`)を準備している間に止まったカメラの範囲を預かり、
/// その範囲での区域のピースの入れ替え(`MunicipalityPuzzleStore.showRegion`)を省く。
///
/// 地図から区域の詳細を開くと、シートの分だけ地図の下を空けた(セーフエリアを広げた)ことでカメラが一度止まり、
/// すぐ後に区域へ寄せる移動が始まる。以前はこの間の範囲でも数百枚のピースを入れ替えてから、寄せた先でもう一度
/// 入れ替えていた。間の入れ替えはシートが出てくる最中に重なり、メインスレッドを止めていた
/// (シミュレータのiPad Pro 13で約190msの止まり。1.8.1 (7)の計測)。寄せる移動が止まれば、その範囲で読み込み直す。
///
/// 寄せる移動を始めなかった(取り消された・依頼が古くなった)ときや、始めても止まった通知が来なかった
/// (すでにその範囲を表示していた)ときは、預かった範囲を返して読み込ませる。ピースが古い範囲のまま残らないように。
///
/// 観測しない参照型にしているのは、カメラが止まるたびに書き換えても`MapScreen`全体を描き直させないため。
@MainActor
final class MapAreaFocusGate {
    struct PendingRegion {
        let region: MKCoordinateRegion
        let scale: BoundaryMapScale?
    }

    /// 準備中の依頼の番号。新しい依頼が来たら古い依頼の後始末で状態を壊さないよう、番号で見分ける。
    private var preparingRequest: Int?
    private var nextRequest = 0
    private var pending: PendingRegion?

    /// 寄せる移動の準備を始める。返した番号を`finishPreparing`に渡す。
    func beginPreparing() -> Int {
        nextRequest += 1
        preparingRequest = nextRequest
        return nextRequest
    }

    /// カメラが止まったときに呼ぶ。寄せる移動の準備中なら範囲を預かってtrueを返す(呼び出し側は読み込まない)。
    /// 準備中でなければ、預かっていた範囲は古くなるので捨て、falseを返す(呼び出し側がこの範囲で読み込む)。
    func deferIfPreparing(_ region: MKCoordinateRegion, scale: BoundaryMapScale?) -> Bool {
        guard preparingRequest != nil else {
            pending = nil
            return false
        }
        pending = PendingRegion(region: region, scale: scale)
        return true
    }

    /// 準備が終わった。寄せる移動を始めなかったなら、預かった範囲を返す(すぐ読み込ませる)。
    /// 始めたなら預かったまま残し、移動が止まった通知(`deferIfPreparing`)で捨てるか、来なければ`takePending`で取り出す。
    /// 新しい依頼に置き換わっていれば何もしない。
    func finishPreparing(_ request: Int, didMoveCamera: Bool) -> PendingRegion? {
        guard preparingRequest == request else { return nil }
        preparingRequest = nil
        return didMoveCamera ? nil : takePending()
    }

    /// 預かっている範囲を取り出す。寄せる移動が止まった通知が来なかったときの後始末。準備中なら取り出さない。
    func takePending() -> PendingRegion? {
        guard preparingRequest == nil else { return nil }
        defer { pending = nil }
        return pending
    }
}

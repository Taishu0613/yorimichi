import SwiftUI
import UIKit

/// 地図の下に浮かせるフッター。見送った街では記録画面を開き直せる。
/// みどころはここでは出さない(図鑑・詳細で見る)。
struct MapCurrentPlaceCard: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let locationIssue: LocationAccessIssue?
    let deferredTown: String?
    let resumeVisit: () -> Void
    let isVisited: Bool
    let statusText: String?
    let errorMessage: String?
    /// 再記録ボタンの見た目の段階。再記録の進行と結果はカードの行を増やさず、このボタンだけで伝える。
    let recordButtonPhase: MapRerecordButtonPhase
    /// 最も新しく記録した場所。まだ1件も記録が無ければnil。
    let latestPlace: SavedPlace?
    let save: () -> Void
    let refresh: () -> Void
    let showRecords: () -> Void
    let showSettings: () -> Void

    /// バーと設定ボタンの高さ。iOS 26のタブバーと同じくらいの高さにする(未計測の目安)。
    /// 文字を大きくした時はバーだけが伸び、設定ボタンは円のまま保つ。
    static let barHeight: CGFloat = 64
    /// バーと設定ボタンの間隔。これより近づくとガラス同士が溶け合って1つの塊に見えるため、離して置く。
    private static let spacing: CGFloat = 12

    var body: some View {
        VStack(spacing: Self.spacing) {
            if let locationIssue {
                // 大きな文字でも地図の下に「旅の記録」と歯車を残し、長い説明だけをスクロールする。
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        ScrollView {
                            LocationAccessGuide(issue: locationIssue)
                        }
                        .frame(maxHeight: 220)
                    } else {
                        LocationAccessGuide(issue: locationIssue)
                    }
                }
                .padding(16)
                .popCard()
            }
            if let deferredTown, locationIssue == nil, statusText == nil {
                Button(action: resumeVisit) {
                    Label("\(deferredTown)の記録に戻る", systemImage: "plus.circle.fill")
                        .frame(minHeight: 36)
                }
                .buttonStyle(.glassProminent)
                .tint(Pop.theme)
            }
            controls
        }
    }

    private var controls: some View {
        // Apple Musicのタブバー(主役のタブのバー+右端に離して置いた丸い検索ボタン)にならい、
        // 主役の「旅の記録」のバーと、右端の設定ボタンを別々のガラスにする。設定ボタンは現在地の状態によらず常に出す。
        // GlassEffectContainerで包むのは、近接したガラスを1回でまとめて描かせ、互いの映り込みを自然にするため。
        GlassEffectContainer(spacing: Self.spacing) {
            HStack(spacing: Self.spacing) {
                recordsBar
                MapSettingsButton(action: showSettings)
            }
        }
    }

    private var recordsBar: some View {
        Group {
                if locationIssue == nil, let statusText {
                    MapLocationStatusRow(status: .locating(statusText), retry: refresh)
                } else if locationIssue == nil, let errorMessage {
                    MapLocationStatusRow(status: .failed(errorMessage), retry: refresh)
                } else {
                    MapRecordsSummaryRow(
                        latestPlace: latestPlace,
                        isVisited: locationIssue == nil && isVisited,
                        recordButtonPhase: recordButtonPhase,
                        onRecord: save,
                        onExpand: showRecords
                    )
                }
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(maxWidth: .infinity, minHeight: Self.barHeight, alignment: .leading)
        .glassEffect(.regular.interactive(), in: .capsule)
    }
}

/// 日本の初回シートと通常の地図で、同じ原因には同じ手順を案内する。
struct LocationAccessGuide: View {
    let issue: LocationAccessIssue

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch issue {
            case .denied:
                Text("今いる街を記録するには")
                    .font(.headline)
                Text("「よりみち」の「位置情報」で「このAppの使用中」を選んでください。")
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    Link("iPhoneの設定を開く", destination: url)
                        .font(.headline)
                        .buttonStyle(.bordered)
                    Text("設定のトップが開いたら「アプリ」→「よりみち」へ。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            case .disabled:
                Text("位置情報サービスがオフです")
                    .font(.headline)
                Text("iPhoneの「設定」→「プライバシーとセキュリティ」→「位置情報サービス」でオンにしてください。")
            case .restricted:
                Text("位置情報の利用が制限されています")
                    .font(.headline)
                Text("位置情報を使うには、保護者または端末の管理者にご相談ください。")
            }
        }
        .font(.subheadline)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// フッター右端の、設定画面を開く丸いボタン。旅の記録のバーとは別のガラスにする。
private struct MapSettingsButton: View {
    let action: () -> Void

    var body: some View {
        Button("設定", systemImage: "gearshape.fill", action: action)
            .labelStyle(.iconOnly)
            .font(.title2)
            .foregroundStyle(.primary)
            .frame(width: MapCurrentPlaceCard.barHeight, height: MapCurrentPlaceCard.barHeight)
            .contentShape(Circle())
            .glassEffect(.regular.interactive(), in: .circle)
    }
}

/// 現在地の取得中・取得失敗を、「旅の記録」の1行(`MapRecordsSummaryRow`)と同じ形(アイコン+見出し+1行の補足
/// +右端のボタン)で見せる。フッターの高さを状態によらず一定に保ち、切り替わりで地図が揺れないようにするため、
/// 行を増やす表示はしない。1行に収まらないエラー文は、補足の部分をタップするとポップオーバーで全文を読める。
private struct MapLocationStatusRow: View {
    enum Status {
        case locating(String)
        case failed(String)
    }

    let status: Status
    let retry: () -> Void

    @State private var isShowingFullMessage = false

    var body: some View {
        HStack(spacing: 12) {
            switch status {
            case .locating(let message):
                HStack(spacing: 12) {
                    icon(systemName: "location.fill", color: .teal, isPulsing: true)
                    texts(title: "現在地", message: message)
                    Spacer(minLength: 0)
                }
                .accessibilityElement(children: .combine)
            case .failed(let message):
                Button {
                    isShowingFullMessage = true
                } label: {
                    HStack(spacing: 12) {
                        icon(systemName: "location.slash.fill", color: .orange, isPulsing: false)
                        texts(title: "現在地を取得できません", message: message)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint("タップで詳細を表示します")
                // シートの中でも全画面のシートに化けず、文言の近くに小さく出す。
                .popover(isPresented: $isShowingFullMessage) {
                    Text(message)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding()
                        .frame(idealWidth: 300)
                        .presentationCompactAdaptation(.popover)
                }

                // 塗りのボタンにする点は再記録ボタン(MapRerecordButton)とそろえる。エラー時は押すと何が起きるかを文字で伝える。
                Button("再確認", systemImage: "arrow.clockwise", action: retry)
                    .font(.footnote.weight(.semibold))
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .accessibilityLabel("現在地を再確認")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 「旅の記録」行の本のアイコンと同じ幅を確保し、状態が切り替わっても見出しの位置がずれないようにする。
    /// 数値で幅を決め打ちしないのは、Dynamic Typeでアイコンが大きくなった時にもそろえるため。
    private func icon(systemName: String, color: Color, isPulsing: Bool) -> some View {
        Image(systemName: "book.closed.fill")
            .font(.title2)
            .hidden()
            .overlay {
                Image(systemName: systemName)
                    .font(.title2)
                    .foregroundStyle(color)
                    .symbolEffect(.pulse, isActive: isPulsing)
            }
            .accessibilityHidden(true)
    }

    private func texts(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.headline)
            Text(message)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
    }
}

/// 折りたたまれた旅の記録そのものを、ミニプレイヤーのような1行で見せる。タップで旅の記録のシートを開く。
///
/// 踏破数・踏破率は地図上の`MapProgressHeader`が常に出しているため、ここでは繰り返さず、
/// ヘッダーに無い「最後にどこを記録したか」だけを添える。ガラスのバー(`MapCurrentPlaceCard`)の面に直接置き、
/// 内側に背景付きのカードを重ねない。
/// 訪問済みの場所でだけ「ピンを立て直す」(再記録)の丸いボタンを右端に添える(未訪問時の記録は誘いシートの専任なので、ここには出さない)。
private struct MapRecordsSummaryRow: View {
    let latestPlace: SavedPlace?
    let isVisited: Bool
    let recordButtonPhase: MapRerecordButtonPhase
    let onRecord: () -> Void
    let onExpand: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onExpand) {
                HStack(spacing: 12) {
                    Image(systemName: "book.closed.fill")
                        .font(.title2)
                        .foregroundStyle(.teal)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("旅の記録")
                            .font(.headline)
                            // 隣の再記録ボタンに押されても見出しは折り返さない(省略するのは下の「最近:」の行)。
                            .fixedSize()
                        latestPlaceText
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("タップで旅の記録を開きます")

            if isVisited {
                MapRerecordButton(phase: recordButtonPhase, action: onRecord)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 相対日時(「昨日」「3日前」など)は時間の経過では自動更新されず、画面が再描画された時点の値になる。
    /// フッターは記録・現在地更新のたびに再描画されるため、この粒度(日単位)なら実用上ずれは目立たない。
    @ViewBuilder
    private var latestPlaceText: some View {
        if let latestPlace {
            Text("最近: \(latestPlace.displayName) · \(Text(latestPlace.savedAt, format: .relative(presentation: .named)))")
        } else {
            Text("訪れた場所を記録すると、ここに残ります")
        }
    }
}

/// 再記録ボタンの見た目の段階。状態として保持せず、MapScreenが「保存中か」(MapViewModel.operation)と
/// 「更新済みを見せている最中か」(MapScreenのrerecordConfirmation)から毎回計算して渡す。
enum MapRerecordButtonPhase: CaseIterable {
    case idle, recording, updated

    fileprivate var accessibilityValue: String {
        switch self {
        case .idle: ""
        case .recording: "記録中"
        case .updated: "更新済み"
        }
    }
}

/// フッターの「ピンを立て直す」(再記録)ボタン。保存中・完了後をこのボタン自身の状態遷移
/// (ピン→記録中のくるくる→チェック→ピン)で見せることで、行を足してフッターの高さを変えずに済ませる。
///
/// Apple Musicのミニプレイヤーの操作ボタンにならい、文字を出さないアイコンだけの丸いボタンにする。
/// 文字付き(「ピンを立て直す」)だとiPhoneの幅ではボタンだけで100pt近く取り、隣の「最近:」の行が
/// 常に「…」で省略されていたため。
///
/// アイコンは`mappin.and.ellipse`(地面に立てたピン)。以前の`arrow.clockwise`は「再読み込み」に見え、
/// 同じフッターの「再確認」(現在地の取り直し)ボタンとも同じ形で区別が付かなかった。
/// 押すと現在地にピンが立つ、という結果そのものを絵にする。
private struct MapRerecordButton: View {
    let phase: MapRerecordButtonPhase
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let idleSymbol = "mappin.and.ellipse"

    /// Reduce Motion時はシンボルの出現エフェクト(拡大を伴う)を使わず、フェードだけにする。
    private var iconTransition: AnyTransition {
        reduceMotion ? .opacity : AnyTransition(.symbolEffect(.appear))
    }

    var body: some View {
        Button(action: action) {
            // 段階ごとに中身(ピン・くるくる・チェック)が入れ替わっても丸の大きさが変わらないよう、
            // 待機中のアイコンを透明に置いて大きさを決め、その上に同じ位置で重ねて切り替える。
            Image(systemName: Self.idleSymbol)
                .hidden()
                .overlay {
                    switch phase {
                    case .idle:
                        Image(systemName: Self.idleSymbol)
                            .transition(iconTransition)
                    case .recording:
                        ProgressView()
                            .controlSize(.small)
                            .transition(.opacity)
                    case .updated:
                        Image(systemName: "checkmark")
                            .foregroundStyle(.teal)
                            .transition(iconTransition)
                    }
                }
        }
        .font(.body.weight(.semibold))
        // フッターのバー自体がガラスなので、ガラスの上にガラスを重ねず、塗りのボタンにする。
        .buttonStyle(.bordered)
        .buttonBorderShape(.circle)
        // バーの幅が狭くても丸が潰れないよう、縮めるのは左の「最近:」の方にする。
        .fixedSize()
        // 記録中は保存が重複しないよう、更新済みの間は結果を読み取れるよう、押せなくする。
        .disabled(phase != .idle)
        // phaseは親の様々な状態変化(ViewModelの保存完了など)から計算されるため、変化の出どころに
        // アニメーションが付いているとは限らない。ボタン側で段階の切り替えに必ずアニメーションを乗せる。
        .animation(.easeInOut(duration: 0.25), value: phase)
        .accessibilityLabel("ピンを立て直す")
        .accessibilityHint("現在地で記録し直します")
        .accessibilityValue(phase.accessibilityValue)
    }
}

import SwiftUI
import UIKit

private let tripControlTint = Color(red: 0, green: 0.39, blue: 0.43)

struct MapTripControl: View {
    let travel: TravelModeStore
    /// リンクから来た人に、開始の操作を見せるか。見せ終わったら`finishGuide`で知らせる。
    var isGuiding = false
    var finishGuide: () -> Void = {}
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL
    @State private var showFailure = false
    @State private var confirm = false
    @State private var swipe = TripStartSwipe()
    @GestureState private var touching = false
    @State private var hold = TripHoldHaptic()
    @State private var pressedAt: Date?
    @State private var hint = 0
    @State private var isHinting = false
    @AccessibilityFocusState private var isStartFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        ZStack(alignment: .leading) {
            if travel.place != nil, let id = travel.activityID {
                HStack(spacing: 0) {
                    Button {
                        travel.showTripSign()
                    } label: {
                        Label("旅行中", systemImage: "signpost.right.fill")
                            .padding(.horizontal, 15)
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("今いる街の標識を表示します")
                    .accessibilityIdentifier("TripSign")
                    Rectangle().fill(.white.opacity(0.5)).frame(width: 1, height: 18)
                    Button {
                        confirm = true
                    } label: {
                        Text("終了")
                            .frame(minWidth: 64, minHeight: 48)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("TripStop")
                    .confirmationDialog("旅行モードを終了しますか？", isPresented: $confirm, titleVisibility: .visible) {
                        Button("旅行を終了", role: .destructive) {
                            if travel.activityID == id { travel.stopByTap() }
                        }
                        Button("キャンセル", role: .cancel) {}
                    }
                }
                .foregroundStyle(.white)
                .glassEffect(.regular.tint(tripControlTint), in: Capsule())
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.86, anchor: .leading)))
            } else {
                startHandle
                .transition(.opacity)
                .alert("旅行モードを開始できませんでした", isPresented: $showFailure) {
                    if travel.needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("設定を開く") { openURL(url) }
                    }
                    Button("閉じる", role: .cancel) {}
                } message: {
                    Text(travel.message ?? "")
                }
            }
        }
        // 旅行中に開いたリンクでは、今の旅行をそのまま見せる。
        .onChange(of: isGuiding && travel.place != nil, initial: true) { _, isTravelling in
            if isTravelling { finishGuide() }
        }
        .animation(reduceMotion ? nil : .spring(duration: 0.34, bounce: 0.18), value: travel.place != nil)
        .buttonStyle(.plain)
        .font(.subheadline.bold())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private var startHandle: some View {
        // 手を動かしても認識器の座標系は固定し、ピースだけを移動する。
        HStack(spacing: 8) {
            Image(systemName: swipe.isReady ? "checkmark.circle.fill" : "chevron.up.2")
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(travel.isEnding ? "終了中…" : swipe.isReady ? "離して開始" : "旅行を開始")
                Text(swipe.isReady ? "戻すと取消" : swipe.isHolding ? "上にスライド" : "長押しして上へ")
                    .font(.caption2.weight(.medium))
            }
        }
        .foregroundStyle(swipe.isReady ? Color.white : (scheme == .dark ? Color.mint : tripControlTint))
        .padding(.horizontal, 16)
        .frame(minHeight: 48)
        .glassEffect(.regular.tint(swipe.isReady ? tripControlTint : Pop.themeTint.opacity(0.75)), in: Capsule())
        .offset(y: -swipe.lift)
        .phaseAnimator([CGFloat(0), -12, 0], trigger: hint) { content, y in
            content.offset(y: reduceMotion ? 0 : y)
        } animation: { _ in .spring(duration: 0.24, bounce: 0.35) }
        .animation(reduceMotion ? nil : .spring(duration: 0.22, bounce: 0.22), value: swipe.isReady)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: swipe.isHolding)
        .background {
            if (swipe.isHolding || isHinting) && !swipe.isReady {
                Capsule()
                    .fill(.ultraThinMaterial)
                    .overlay {
                        Capsule().strokeBorder(tripControlTint, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
                    }
                    .overlay {
                        Image(systemName: "arrow.up")
                            .font(.headline.bold())
                            .foregroundStyle(tripControlTint)
                    }
                    .offset(y: -TripStartSwipe.socketHeight)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            }
        }
        .contentShape(Capsule())
        .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
            .updating($touching) { _, touching, _ in touching = true }
            .onChanged { value in
                if pressedAt == nil { pressedAt = value.time }
            }
            .onEnded { value in
                guard let start = pressedAt else { return }
                // 普通のタップでは始めず、上へ動かす行き先を見せて操作を伝える。
                guard TripStartSwipe.isTap(duration: value.time.timeIntervalSince(start), offset: value.translation),
                      phase == .active, !travel.isEnding, travel.place == nil else { return }
                hint += 1
            })
        .task(id: hint) {
            guard hint > 0 else { return }
            withAnimation(.easeOut(duration: 0.18)) { isHinting = true }
            do { try await Task.sleep(for: .seconds(1.6)) } catch { return }
            withAnimation(.easeOut(duration: 0.18)) { isHinting = false }
        }
        .task(id: isGuiding && phase == .active && !travel.isEnding) {
            guard isGuiding, phase == .active, !travel.isEnding, travel.place == nil else { return }
            // 画面が落ち着いてから、行き先を出したまま3回はずませる。途中で触ったら操作に任せる。
            do {
                try await Task.sleep(for: .milliseconds(700))
                isStartFocused = true
                for _ in 0..<3 {
                    hint += 1
                    try await Task.sleep(for: .milliseconds(1500))
                }
            } catch { return }
            finishGuide()
        }
        .onChange(of: touching) { _, down in
            if down && isGuiding { finishGuide() }
            if !down { pressedAt = nil }
            if down && phase == .active && !travel.isEnding && travel.place == nil { hold.begin() }
            else { hold.end() }
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: swipe.isReady) { _, ready in ready }
        .gesture(MapLongPressGesture { event in
            guard phase == .active, !travel.isEnding, travel.place == nil else {
                swipe = TripStartSwipe()
                return
            }
            switch event {
            case .ended, .cancelled: hold.end()
            default: break
            }
            if swipe.handle(event) {
                travel.start()
                showFailure = travel.place == nil && travel.message != nil
            }
        })
        .onChange(of: phase) { _, _ in hold.end(); swipe = TripStartSwipe() }
        .onDisappear {
            hold.end()
            swipe = TripStartSwipe()
            // 数を残すと、旅行を終えてこのボタンが戻ったときに、前の案内がもう一度出る。
            hint = 0
            isHinting = false
        }
        .accessibilityElement(children: .ignore)
        .accessibilityFocused($isStartFocused)
        .accessibilityIdentifier("TripStart")
        .accessibilityLabel(travel.isEnding ? "終了中" : "旅行を開始")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            travel.startByTap()
            showFailure = travel.place == nil && travel.message != nil
        }
        .disabled(travel.isEnding)
    }

}

struct MapTripReading: View {
    let travel: TravelModeStore
    let compact: Bool
    let open: (String) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    // 本文の開閉だけを地図が持つ。読み物の切り替えはロック画面と共有する。
    @State private var folded: Bool?
    private var collapsed: Bool { folded ?? compact }

    var body: some View {
        Group {
            if let guide = travel.place?.guide, let id = travel.activityID {
                VStack(alignment: .leading, spacing: 0) {
                    header(guide, id: id)
                    if !collapsed {
                        Button {
                            guard travel.activityID == id, travel.place?.guide == guide else { return }
                            open(guide.code)
                        } label: {
                            HStack(spacing: 6) {
                                reading(guide)
                                Image(systemName: "chevron.right").font(.caption.bold())
                            }
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                        }
                        .accessibilityHint("市区町村の詳細を開きます")
                        .accessibilityIdentifier("TripRead")
                    }
                }
                .padding(.leading, 16)
                .padding(.trailing, 8)
                .padding(.vertical, 2)
                .padding(.bottom, collapsed ? 0 : 10)
                .buttonStyle(.plain)
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 24))
            }
        }
        .onChange(of: travel.activityID) { folded = nil }
    }

    private func header(_ guide: TravelAttributes.Guide, id: String) -> some View {
        HStack(spacing: 4) {
            Label(guide.showsLegend ? "都市伝説" : "みどころ",
                  systemImage: guide.showsLegend ? "moon.stars.fill" : "sparkles")
                .foregroundStyle(guide.showsLegend
                                 ? (scheme == .dark ? Color.purple.mix(with: .white, by: 0.5) : Pop.legend)
                                 : (scheme == .dark ? Color.mint : tripControlTint))
            Spacer(minLength: 0)
            if guide.legend != nil {
                Button {
                    Task { await travel.toggleLegend(tripID: id, code: guide.code) }
                } label: {
                    Label(guide.showsLegend ? "みどころ" : "都市伝説", systemImage: "arrow.left.arrow.right")
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.primary.opacity(0.08), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(guide.showsLegend ? "みどころを表示" : "都市伝説を表示")
                .accessibilityIdentifier("TripToggle")
            }
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { folded = !collapsed }
            } label: {
                Image(systemName: collapsed ? "chevron.up" : "chevron.down")
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel(collapsed ? "読み物を開く" : "読み物を畳む")
            .accessibilityIdentifier("TripFold")
        }
        .font(.footnote.bold())
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }

    private func reading(_ guide: TravelAttributes.Guide) -> some View {
        Text(guide.reading)
            .font(.subheadline)
            .multilineTextAlignment(.leading)
            .lineLimit(2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.trailing, 6)
    }
}

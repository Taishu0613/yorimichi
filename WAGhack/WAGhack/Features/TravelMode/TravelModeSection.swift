import SwiftUI
import UIKit

struct TravelModeSection: View {
    @Environment(TravelModeStore.self) private var travel: TravelModeStore?
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let travel {
            Section {
                if let place = travel.place {
                    if place.prefectureCode.isEmpty {
                        Label("現在地を確認中", systemImage: "location.magnifyingglass")
                    } else {
                        VStack(alignment: .leading, spacing: 4) {
                            Label(place.prefecture + place.municipality, systemImage: "location.fill")
                            if let guide = place.guide {
                                Text(guide.isRecorded ? "記録済み" : "未記録")
                                    .font(.subheadline.bold())
                            }
                            Text("最後の確認 \(place.updatedAt, style: .time)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button(role: .destructive) {
                        travel.stopByTap()
                    } label: {
                        Label("旅行モードを終了", systemImage: "stop.circle")
                    }
                } else {
                    Button {
                        travel.startByTap()
                    } label: {
                        Label(travel.isEnding ? "終了中…" : "旅行モードを開始", systemImage: "suitcase.rolling")
                    }
                    .disabled(travel.isEnding)
                    .tint(.teal)
                }
                TravelSignPicker(travel: travel)
                Toggle("県境を越えたら通知", isOn: Binding(
                    get: { travel.borders.enabled }, set: { travel.borders.setEnabled($0) }
                ))
                .onAppear { travel.borders.check() }
                Toggle("市区町村が変わったら通知", isOn: Binding(
                    get: { travel.borders.townsEnabled }, set: { travel.borders.setTownsEnabled($0) }
                ))
                if travel.borders.enabled || travel.borders.townsEnabled {
                    Text("旅行中、地図では街の標識を表示します。アプリが背面にあるときは、選んだ境界を越えるとiPhoneまたはApple Watchにお知らせします。音が鳴るのは、県境を越えたときと、まだ記録していない街に入ったときだけです。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if travel.borders.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("設定で通知を許可する") { openURL(url) }
                    }
                }
                TravelAutomationControls(automation: travel.automation)
                if let message = travel.message {
                    Text(message).font(.footnote)
                    if travel.needsSettings, let url = URL(string: UIApplication.openSettingsURLString) {
                        Button("設定アプリを開く") { openURL(url) }
                    }
                }
            } header: {
                PopSectionHeader(title: "旅行モード", marker: Pop.themeSoft)
            } footer: {
                Text("旅行中は画面をロックしても位置情報を使い、ロック画面に都道府県と市区町村名を表示します。電池の消費が増えるため、旅が終わったら終了してください。iOSの制限により、最長8時間で自動的に終わり、通知でお知らせします。訪問の自動記録は別の設定です。")
            }
        }
    }
}

private struct TravelAutomationControls: View {
    @Bindable var automation: TravelAutomation
    @Environment(\.openURL) private var openURL

    var body: some View {
        Toggle("高速移動時に自動開始", isOn: Binding(
            get: { automation.enabled }, set: { automation.setEnabled($0) }
        ))
        if automation.enabled {
            Toggle("充電中のみ自動開始", isOn: $automation.requiresPower)
            Toggle("自動で開始した旅行を自動終了", isOn: $automation.autoEnd)
            Text("時速80km以上を検知すると、アプリ使用中は自動で開始します。バックグラウンドでは通知をタップして開始できます。充電の条件は開始時のみです。")
                .font(.footnote).foregroundStyle(.secondary)
            if automation.autoEnd {
                Text("高速移動を30分間検知しないと終了します。手動で始めた旅行は対象外です。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let hint = automation.settingsHint, let url = URL(string: UIApplication.openSettingsURLString) {
                Text(hint).font(.footnote)
                Button("通知・位置情報などの設定を開く") { openURL(url) }
            }
        }
    }
}

private struct TravelSignPicker: View {
    let travel: TravelModeStore
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("標識のデザイン").font(.subheadline.bold())
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 8))
            layout {
                choice(.yorimichi, title: "よりみち")
                choice(.road, title: "高速道路風")
                choice(.station, title: "駅名標風")
            }
            Text("ロック画面、展開したDynamic Island、地図の標識に反映されます。駅名標風は地域によって色が変わります。")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func choice(_ style: TravelSignStyle, title: String) -> some View {
        let selected = travel.signStyle == style
        return Button {
            travel.setSignStyle(style)
        } label: {
            VStack(spacing: 7) {
                preview(style)
                    .frame(height: 58)
                    .dynamicTypeSize(...DynamicTypeSize.large)
                    .accessibilityHidden(true)
                HStack(spacing: 4) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.green : Color.secondary)
                    Text(title).lineLimit(1).minimumScaleFactor(0.7)
                }
                .font(.subheadline.bold())
            }
            .padding(7)
            .frame(maxWidth: .infinity)
            .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(selected ? Color.green : Color.secondary.opacity(0.3), lineWidth: selected ? 2 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(style.rawValue.capitalized + "Style")
    }

    @ViewBuilder
    private func preview(_ style: TravelSignStyle) -> some View {
        let place = travel.place?.guide == nil ? nil : travel.place
        let town = place?.municipality ?? "鎌倉市"
        let prefecture = place?.prefecture ?? "神奈川県"
        Group {
            switch style {
            case .yorimichi:
                HStack(spacing: 5) {
                    TravelTownMap(prefectureCode: place?.prefectureCode ?? "14", municipalityCode: place?.guide?.code ?? "14204",
                                  isRecorded: true, night: false, size: CGSize(width: 34, height: 58), side: 70)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(prefecture).font(.caption2.bold()).foregroundStyle(TravelPalette.muted)
                        TravelTownName(name: town, font: .subheadline.weight(.black), marker: TravelPalette.yellow)
                            .padding(.horizontal, -4)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundStyle(TravelPalette.ink)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white, in: RoundedRectangle(cornerRadius: 9))
                .clipShape(RoundedRectangle(cornerRadius: 9))
            case .station:
                VStack(spacing: 1) {
                    Text(town).font(.headline.bold())
                    if let roman = place == nil ? "Kamakura-shi" : place?.townRoman {
                        Text(roman).font(.system(size: 10))
                    }
                    StationStripe().fill((place?.stationRegion ?? .east).color).frame(height: 6)
                }
                .padding(.horizontal, 5)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.white, in: RoundedRectangle(cornerRadius: 7))
            case .road:
                HStack(spacing: 5) {
                    Image("TravelShape" + (place?.prefectureCode ?? "14"))
                        .resizable().scaledToFit().frame(width: 23, height: 23)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(prefecture).font(.caption2)
                        Text(town).font(.headline.bold())
                    }
                }
                .padding(.horizontal, 7)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(red: 0, green: 0.35, blue: 0.26), in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(.white).padding(3) }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.55)
    }
}

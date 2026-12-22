import SwiftUI
import WidgetKit

struct FaceEntry: TimelineEntry {
    let date: Date
    let town: WristTown?
}

struct FaceProvider: TimelineProvider {
    func placeholder(in context: Context) -> FaceEntry { FaceEntry(date: .now, town: nil) }
    func getSnapshot(in context: Context, completion: @escaping (FaceEntry) -> Void) {
        completion(entry())
    }
    private func entry() -> FaceEntry {
        let data = WristCache.read()
        return FaceEntry(date: .now, town: data?.fresh(at: .now) == true ? data : nil)
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FaceEntry>) -> Void) {
        let current = entry()
        var entries = [current]
        if let town = current.town {
            entries.append(FaceEntry(date: town.updatedAt.addingTimeInterval(300), town: nil))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

struct FaceView: View {
    let entry: FaceEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        HStack {
            if let town = entry.town {
                Image("TravelShape" + town.prefectureCode)
                    .resizable().scaledToFit().widgetAccentable()
                    .accessibilityLabel(town.prefecture)
                if family == .accessoryRectangular {
                    VStack(alignment: .leading) {
                        Text(town.prefecture).font(.caption2).foregroundStyle(.secondary)
                        Text(town.municipality).font(.headline).lineLimit(1).minimumScaleFactor(0.65)
                    }
                }
            } else {
                Image(systemName: "location.circle").font(.title2)
                if family == .accessoryRectangular { Text("現在地を確認").font(.caption) }
            }
        }
        .privacySensitive()
        .containerBackground(.clear, for: .widget)
        .widgetURL(URL(string: "yorimichi-watch://current"))
    }
}

@main
struct WatchFace: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "WristPlace", provider: FaceProvider()) { FaceView(entry: $0) }
            .configurationDisplayName("よりみち")
            .description("直近に確認した都道府県の形を表示します。")
            .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}

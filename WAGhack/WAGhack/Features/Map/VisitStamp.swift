import MapKit
import SwiftData
import SwiftUI

/// 地図の目印、初訪問、最近の記録で同じ街の形を使う。
struct VisitStamp: View {
    let code: String
    let store: SilhouetteMapStore?
    let size: CGFloat
    var isSelected = false

    var body: some View {
        let ink = isSelected ? Color(red: 0, green: 0.40, blue: 0.42) : Color(red: 0.77, green: 0.22, blue: 0.14)
        ZStack {
            Circle().fill(Color(red: 1, green: 0.98, blue: 0.93))
            Circle().strokeBorder(ink, lineWidth: size * 0.045)
            Circle().strokeBorder(ink, lineWidth: 1).padding(size * 0.085)
            if let map = store?.stampMaps[code] {
                SilhouetteShape(rings: map.areas.flatMap(\.rings), aspectRatio: map.aspectRatio)
                    .fill(ink)
                    .padding(size * 0.21)
                    .clipShape(Circle().inset(by: size * 0.12))
            } else {
                Image(systemName: "checkmark")
                    .font(.system(size: size * 0.36, weight: .heavy))
                    .foregroundStyle(ink)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
        .task(id: code) {
            await store?.loadStampsIfNeeded(prefecture: String(code.prefix(2)))
        }
    }
}

struct VisitMarkers: MapContent {
    let places: [SavedPlace]
    let selection: PersistentIdentifier?
    let store: SilhouetteMapStore
    let stampRegion: MKMapRect?

    var body: some MapContent {
        ForEach(places) { place in
            if let stampRegion, stampRegion.contains(MKMapPoint(place.coordinate)), let code = place.municipality?.code {
                Annotation(place.displayName, coordinate: place.coordinate, anchor: .bottom) {
                    VStack(spacing: -2) {
                        VisitStamp(code: code, store: store, size: 40, isSelected: selection == place.persistentModelID)
                            .background(Circle().fill(.white).padding(-2))
                        Circle().fill(.white).frame(width: 7, height: 7)
                    }
                    .shadow(color: .black.opacity(0.24), radius: 2, y: 2)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(place.displayName)、記録済み")
                    .accessibilityValue(Text(place.savedAt, style: .date))
                    .accessibilityAddTraits(.isButton)
                }
                .tag(place.persistentModelID)
            } else {
                Marker(place.displayName, systemImage: "checkmark", coordinate: place.coordinate)
                    .tint(selection == place.persistentModelID ? .teal : .orange)
                    .tag(place.persistentModelID)
            }
        }
    }
}

extension MapScreen {
    /// 広域はMapKitの標準ピン。画面外の街までスタンプを読み込まないよう、少し先までに限る。
    var stampRegion: MKMapRect? {
        guard let rect = camera.visibleMapRect,
              let scale = BoundaryMapScale(visibleRect: rect, mapWidthPoints: camera.mapWidth),
              MapProgressPageZoomPolicy.shouldSwitchToMunicipalities(visibleWidthMeters: scale.visibleWidthMeters)
        else { return nil }
        return rect.insetBy(dx: -rect.width * 0.2, dy: -rect.height * 0.2)
    }
}

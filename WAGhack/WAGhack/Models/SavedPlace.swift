//
//  SavedPlace.swift
//  WAGhack
//

import CoreLocation
import Foundation
import SwiftData

@Model
final class SavedPlace {
    var address: String
    var latitude: Double
    var longitude: Double
    var savedAt: Date
    /// 旧版は最終記録だけを保存していた。初訪問日を推測せず、旧記録の回数は確認できる下限とする。
    var firstVisitedAt: Date?
    var visitCount: Int?
    var municipality: Municipality?

    init(
        address: String,
        latitude: Double,
        longitude: Double,
        savedAt: Date = .now,
        municipality: Municipality? = nil
    ) {
        self.address = address
        self.latitude = latitude
        self.longitude = longitude
        self.savedAt = savedAt
        self.municipality = municipality
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var displayName: String {
        municipality?.municipalityName ?? address
    }

    @MainActor
    func update(with visit: MunicipalityVisit) {
        address = visit.localizedAddress
        latitude = visit.location.coordinate.latitude
        longitude = visit.location.coordinate.longitude
        let now = Date.now
        // 自動・手動いずれも記録操作でのみ加算し、保存失敗時は他の変更と一緒にロールバックする。
        // 同じ日に何度記録し直しても1回の訪問として数える。
        let previousCount = visitCount ?? 1
        if !Calendar.current.isDate(savedAt, inSameDayAs: now), previousCount < Int(Int32.max) {
            visitCount = previousCount + 1
        }
        savedAt = now
        municipality = visit.municipality
    }
}

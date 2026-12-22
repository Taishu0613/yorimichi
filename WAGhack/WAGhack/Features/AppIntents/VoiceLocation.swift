import CoreLocation
import Foundation

@MainActor
enum VoiceLocation {
    enum Failure: LocalizedError {
        case permission, unavailable

        var errorDescription: String? {
            switch self {
            case .permission: "設定でよりみちの位置情報を使用中に許可し、正確な位置情報をオンにしてください。"
            case .unavailable: "今いる街を確認できませんでした。少し移動してからもう一度お試しください。"
            }
        }
    }

    static func code() async throws -> String {
        try Task.checkCancellation()
        let manager = CLLocationManager()
        guard permitted(manager) else { throw Failure.permission }
        let fix: CLLocation
        if let cached = manager.location, usable(cached, now: .now) {
            fix = cached
        } else {
            fix = try await SingleFix().request(manager)
        }
        try Task.checkCancellation()
        guard usable(fix, now: .now) else { throw Failure.unavailable }
        let result = await AlertBoundaryLookup().lookup(fix)
        try Task.checkCancellation()
        guard permitted(manager) else { throw Failure.permission }
        guard case .inside(let code) = result, usable(fix, now: .now) else { throw Failure.unavailable }
        return code
    }

    static func usable(_ fix: CLLocation, now: Date) -> Bool {
        let age = now.timeIntervalSince(fix.timestamp)
        // 境界照合の余白50mより遠くへ移動した可能性があれば再測位する。
        return (0...10).contains(age) && max(0, fix.speed) * age <= 50
            && (0...100).contains(fix.horizontalAccuracy)
            && CLLocationCoordinate2DIsValid(fix.coordinate)
    }

    private static func permitted(_ manager: CLLocationManager) -> Bool {
        [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus)
            && manager.accuracyAuthorization == .fullAccuracy
    }

    // 照会ごとに専用のマネージャーを使い、旅行モードの測位を止めない。
    @MainActor
    private final class SingleFix: NSObject, CLLocationManagerDelegate {
        private var pending: CheckedContinuation<CLLocation, Error>?
        private var timeout: Task<Void, Never>?

        func request(_ manager: CLLocationManager) async throws -> CLLocation {
            defer {
                timeout?.cancel()
                manager.stopUpdatingLocation()
                manager.delegate = nil
            }
            return try await withTaskCancellationHandler {
                try Task.checkCancellation()
                return try await withCheckedThrowingContinuation { continuation in
                    pending = continuation
                    manager.delegate = self
                    manager.desiredAccuracy = kCLLocationAccuracyBest
                    manager.requestLocation()
                    timeout = Task {
                        try? await Task.sleep(for: .seconds(6))
                        if !Task.isCancelled { finish(.failure(Failure.unavailable)) }
                    }
                }
            } onCancel: {
                Task { @MainActor in self.finish(.failure(CancellationError())) }
            }
        }

        private func finish(_ result: Result<CLLocation, Error>) {
            let continuation = pending
            pending = nil
            continuation?.resume(with: result)
        }

        func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
            guard let fix = locations.last else { return finish(.failure(Failure.unavailable)) }
            finish(.success(fix))
        }

        func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
            finish(.failure(VoiceLocation.permitted(manager) ? Failure.unavailable : Failure.permission))
        }
    }
}

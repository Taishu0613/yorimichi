import CoreLocation
import CryptoKit
import Foundation

nonisolated enum AlertBoundaryResult: Equatable, Sendable {
    case inside(String)
    /// 境界付近・海上・所属未定地は通知や自動記録を保留する。
    case uncertain
    /// 索引が使えない・読み出し上限超過時だけ、従来の頻度で住所を照合できる。
    case unavailable
}

/// 旅行中の表示に限り、単一の区域に入ったものの境界までの余裕がない点を候補として返す。
nonisolated enum TravelBoundaryResult: Equatable, Sendable {
    case inside(String)
    case near(String)
    case uncertain
    case unavailable
}

/// 位置イベントを受けたときだけ同梱のLOD4の候補行を読む。地図の描画キャッシュとは独立。
actor AlertBoundaryLookup {
    private let root: URL
    private var index: Data?
    private var invalidIndex = false
    // 通知・自動記録は従来どおり64KiB。旅行中と、WatchやSiriで街を尋ねた時は離島の多い県でも判定できるよう
    // 同梱索引の候補合計の最大値（約623KiB）を上回る枠を用意する。
    private enum Purpose: Int {
        case alert = 65_536
        case travel = 786_432
    }

    private var anchor: (purpose: Purpose, center: CLLocationCoordinate2D, radius: Double, code: String)?

    init(root: URL = Bundle.main.resourceURL ?? Bundle.main.bundleURL) {
        self.root = root
    }

    func clear() {
        index = nil
        anchor = nil
    }

    func lookup(_ location: CLLocation) -> AlertBoundaryResult {
        switch resolve(location, for: .alert) {
        case .inside(let code): .inside(code)
        case .near, .uncertain: .uncertain
        case .unavailable: .unavailable
        }
    }

    func travelLookup(_ location: CLLocation) -> TravelBoundaryResult {
        resolve(location, for: .travel)
    }

    /// WatchとSiriの単発の問い合わせ用。境界までの余裕がない点では答えない。
    func currentTown(_ location: CLLocation) -> String? {
        guard case .inside(let code) = resolve(location, for: .travel) else { return nil }
        return code
    }

    private func resolve(_ location: CLLocation, for purpose: Purpose) -> TravelBoundaryResult {
        let point = location.coordinate
        guard CLLocationCoordinate2DIsValid(point), (0...1_000).contains(location.horizontalAccuracy) else {
            return .uncertain
        }
        // 測位精度は誤差の上限ではない。LOD4の簡略化(20m)も考慮して余裕を取る。
        let margin = location.horizontalAccuracy + 50
        if let anchor, anchor.purpose == purpose, Self.distance(point, anchor.center) + margin < anchor.radius {
            return .inside(anchor.code)
        }
        anchor = nil
        guard !invalidIndex else { return .unavailable }
        if index == nil {
            do {
                let bytes = try Data(contentsOf: root.appendingPathComponent("AlertBounds.bin"))
                let manifest = try Data(contentsOf: root.appendingPathComponent("manifest.json"))
                guard bytes.count > 32, (bytes.count - 32).isMultiple(of: 28),
                      bytes.prefix(32).elementsEqual(SHA256.hash(data: manifest)) else {
                    invalidIndex = true
                    return .unavailable
                }
                index = bytes
            } catch {
                return .unavailable
            }
        }
        guard let index, let matches = Self.candidates(in: index, at: point, byteLimit: purpose.rawValue) else { return .unavailable }
        do {
            var match: (radius: Double, code: String)?
            for row in matches {
                let area = try read(row)
                guard let polygon = area.polygons.first(where: { AreaHitTest.contains(point, in: $0) }) else { continue }
                // 所属未定地のコードは都道府県と重複する。複数区域に重なる点も確定しない。
                guard row.code % 1_000 != 0, match == nil else { return .uncertain }
                let radius = Self.clearance(from: point, in: polygon)
                if purpose == .alert && radius <= margin { return .uncertain }
                match = (radius, area.code)
            }
            guard let match else { return .uncertain }
            // 最後まで候補を走査し、重複区域を除外してから表示候補にする。候補は再利用しない。
            guard match.radius > margin else { return .near(match.code) }
            anchor = (purpose, point, match.radius, match.code)
            return .inside(match.code)
        } catch {
            return .unavailable
        }
    }

    private nonisolated struct Row {
        let code: UInt32
        let offset: UInt32
        let length: Int
    }

    /// SHA256の後に28バイトずつ。緯度経度は外側に丸めた百万分の一度。候補全体の上限を読む前に確認する。
    private static func candidates(in index: Data, at point: CLLocationCoordinate2D, byteLimit: Int) -> [Row]? {
        let x = point.longitude * 1_000_000
        let y = point.latitude * 1_000_000
        return index.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) -> [Row]? in
            func word(_ offset: Int) -> UInt32 {
                UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self))
            }
            var remaining = byteLimit
            var rows: [Row] = []
            for i in stride(from: 32, to: bytes.count, by: 28) {
                guard Double(Int32(bitPattern: word(i))) <= x, Double(Int32(bitPattern: word(i + 8))) >= x,
                      Double(Int32(bitPattern: word(i + 4))) <= y, Double(Int32(bitPattern: word(i + 12))) >= y else { continue }
                let length = Int(word(i + 24))
                guard length > 0, length <= remaining else { return nil }
                remaining -= length
                rows.append(Row(code: word(i + 16), offset: word(i + 20), length: length))
            }
            return rows
        }
    }

    private func read(_ row: Row) throws -> AdministrativeBoundary {
        let prefecture = String(format: "%02u", row.code / 1_000)
        let path = "municipalities/lod4_20m/municipality_\(prefecture)_lod4.geojson"
        let file = try FileHandle(forReadingFrom: root.appendingPathComponent(path))
        defer { file.closeFile() }
        try file.seek(toOffset: UInt64(row.offset))
        guard let feature = try file.read(upToCount: row.length), feature.count == row.length else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var collection = Data("{\"features\":[".utf8)
        collection.append(feature)
        collection.append(contentsOf: "]}".utf8)
        let areas = try BoundaryGeoJSONDecoder().decode(collection)
        guard areas.count == 1, let area = areas.first, area.code == String(format: "%05u", row.code),
              area.prefectureCode == prefecture, !area.polygons.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return area
    }

    // 国内の1度の距離より小さな固定値で平面に投影。境界までの距離を過大評価しないよう
    // 経度方向も北端に合わせる。再利用判定の移動量も必ず同じ座標系で計算する。
    private static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        hypot((a.longitude - b.longitude) * 76_000, (a.latitude - b.latitude) * 110_000)
    }

    static func clearance(from point: CLLocationCoordinate2D, in polygon: BoundaryPolygon) -> Double {
        var minimum = Double.infinity
        for ring in [polygon.exterior] + polygon.holes {
            guard let last = ring.last, ring.count >= 3 else { return 0 }
            var x = (last.longitude - point.longitude) * 76_000
            var y = (last.latitude - point.latitude) * 110_000
            for coordinate in ring {
                let nextX = (coordinate.longitude - point.longitude) * 76_000
                let nextY = (coordinate.latitude - point.latitude) * 110_000
                let dx = nextX - x
                let dy = nextY - y
                let lengthSquared = dx * dx + dy * dy
                let t = lengthSquared > 0 ? min(1, max(0, -(x * dx + y * dy) / lengthSquared)) : 0
                let u = x + dx * t
                let v = y + dy * t
                minimum = min(minimum, u * u + v * v)
                x = nextX
                y = nextY
            }
        }
        return minimum.squareRoot()
    }
}

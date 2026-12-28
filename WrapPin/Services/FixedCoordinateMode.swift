import Foundation

struct SimulationCoordinates: Equatable, Sendable {
    let latitude: Double
    let longitude: Double

    init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }

    init(_ target: LocationTarget) {
        self.init(latitude: target.latitude, longitude: target.longitude)
    }
}

enum FixedCoordinateMode: String, CaseIterable, Codable, Sendable {
    case gcj02
    case wgs84

    static func recommended(for target: LocationTarget) -> Self {
        guard target.coordinatesAreWGS84 != true else { return .wgs84 }
        return MainlandCoordinateBoundary.contains(latitude: target.latitude, longitude: target.longitude) ? .gcj02 : .wgs84
    }
}

private enum MainlandCoordinateBoundary {
    private struct Polygon {
        let rings: [[[Double]]]
        let latitudeRange: ClosedRange<Double>
        let longitudeRange: ClosedRange<Double>

        init?(rings: [[[Double]]]) {
            guard let outer = rings.first, let first = outer.first else { return nil }
            var bottom = first[1], top = first[1], left = first[0], right = first[0]
            for point in outer {
                bottom = min(bottom, point[1])
                top = max(top, point[1])
                left = min(left, point[0])
                right = max(right, point[0])
            }
            self.rings = rings
            latitudeRange = bottom...top
            longitudeRange = left...right
        }

        func contains(latitude: Double, longitude: Double) -> Bool {
            guard latitudeRange.contains(latitude), longitudeRange.contains(longitude),
                  let outer = rings.first,
                  Self.isInside(outer, latitude: latitude, longitude: longitude) else { return false }
            return !rings.dropFirst().contains { Self.isInside($0, latitude: latitude, longitude: longitude) }
        }

        private static func isInside(_ ring: [[Double]], latitude: Double, longitude: Double) -> Bool {
            guard var previous = ring.last else { return false }
            var inside = false
            for point in ring {
                if (point[1] > latitude) != (previous[1] > latitude) {
                    let crossing = point[0] + (previous[0] - point[0]) *
                        (latitude - point[1]) / (previous[1] - point[1])
                    if longitude < crossing { inside.toggle() }
                }
                previous = point
            }
            return inside
        }
    }

    // Natural Earth v5.1.2, 1:10m Admin 0 countries, record ADM0_A3=CHN.
    // Public domain: https://www.naturalearthdata.com/about/terms-of-use/
    private static let polygons: [Polygon] = {
        var resource = Bundle.main.url(forResource: "GCJ02MainlandBoundary", withExtension: "json")
#if os(macOS)
        if resource == nil {
            resource = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appending(path: "WrapPin/Resources/GCJ02MainlandBoundary.json")
        }
#endif
        guard let resource, let data = try? Data(contentsOf: resource),
              let records = try? JSONDecoder().decode([[[[Double]]]].self, from: data),
              records.allSatisfy({ $0.allSatisfy({ $0.allSatisfy({ $0.count == 2 }) }) }) else { return [] }
        return records.compactMap(Polygon.init(rings:))
    }()

    static func contains(latitude: Double, longitude: Double) -> Bool {
        polygons.contains { $0.contains(latitude: latitude, longitude: longitude) }
    }
}

enum FixedCoordinateTransform {
    private static let semiMajorAxis = 6_378_245.0
    private static let eccentricitySquared = 0.00669342162296594323

    static func coordinates(
        for target: LocationTarget,
        mode: FixedCoordinateMode
    ) -> SimulationCoordinates {
        let original = SimulationCoordinates(target)
        guard mode == .gcj02, abs(target.latitude) < 80 else { return original }

        // Invert the location-dependent GCJ-02 projection for the selected
        // point. This mode is user-selectable in the test build, including
        // outside mainland China, so users can compare the two interpretations.
        var candidate = original
        for _ in 0..<8 {
            let projected = wgs84ToGCJ02(candidate)
            let latitudeError = projected.latitude - original.latitude
            let longitudeError = projected.longitude - original.longitude
            candidate = SimulationCoordinates(
                latitude: candidate.latitude - latitudeError,
                longitude: candidate.longitude - longitudeError
            )
            if max(abs(latitudeError), abs(longitudeError)) < 0.000000001 { break }
        }
        return candidate
    }

    private static func wgs84ToGCJ02(_ coordinate: SimulationCoordinates) -> SimulationCoordinates {
        let x = coordinate.longitude - 105.0
        let y = coordinate.latitude - 35.0
        var latitudeDelta = latitudeTransform(x: x, y: y)
        var longitudeDelta = longitudeTransform(x: x, y: y)
        let radianLatitude = coordinate.latitude / 180.0 * .pi
        let sine = sin(radianLatitude)
        let magic = 1.0 - eccentricitySquared * sine * sine
        let root = sqrt(magic)
        latitudeDelta = latitudeDelta * 180.0 /
            ((semiMajorAxis * (1.0 - eccentricitySquared)) / (magic * root) * .pi)
        longitudeDelta = longitudeDelta * 180.0 /
            (semiMajorAxis / root * cos(radianLatitude) * .pi)
        return SimulationCoordinates(
            latitude: coordinate.latitude + latitudeDelta,
            longitude: coordinate.longitude + longitudeDelta
        )
    }

    private static func latitudeTransform(x: Double, y: Double) -> Double {
        var value = -100.0 + 2.0 * x + 3.0 * y + 0.2 * y * y
            + 0.1 * x * y + 0.2 * sqrt(abs(x))
        value += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        value += (20.0 * sin(y * .pi) + 40.0 * sin(y / 3.0 * .pi)) * 2.0 / 3.0
        value += (160.0 * sin(y / 12.0 * .pi) + 320.0 * sin(y * .pi / 30.0)) * 2.0 / 3.0
        return value
    }

    private static func longitudeTransform(x: Double, y: Double) -> Double {
        var value = 300.0 + x + 2.0 * y + 0.1 * x * x
            + 0.1 * x * y + 0.1 * sqrt(abs(x))
        value += (20.0 * sin(6.0 * x * .pi) + 20.0 * sin(2.0 * x * .pi)) * 2.0 / 3.0
        value += (20.0 * sin(x * .pi) + 40.0 * sin(x / 3.0 * .pi)) * 2.0 / 3.0
        value += (150.0 * sin(x / 12.0 * .pi) + 300.0 * sin(x / 30.0 * .pi)) * 2.0 / 3.0
        return value
    }
}

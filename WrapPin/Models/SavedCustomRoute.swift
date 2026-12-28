import CoreLocation
import Foundation

enum CustomRouteRoutingStyle: String, Codable, CaseIterable, Hashable, Identifiable, Sendable {
    case straightLine
    case walkingRoads
    case drivingRoads

    var id: Self { self }

    var isRoadRouted: Bool {
        self != .straightLine
    }

    var shortTitle: String {
        switch self {
        case .straightLine: String(localized: "Straight line")
        case .walkingRoads: String(localized: "Walking")
        case .drivingRoads: String(localized: "Driving")
        }
    }

    static let maximumRoadWaypointCount = 25
}

struct SavedCustomRoutePoint: Codable, Hashable, Sendable {
    let latitude: Double
    let longitude: Double
    let name: String?
    let address: String?

    init(latitude: Double, longitude: Double, name: String? = nil, address: String? = nil) {
        self.latitude = latitude
        self.longitude = longitude
        self.name = name
        self.address = address
    }

    init(waypoint: RouteWaypoint) {
        self.latitude = waypoint.coordinate.latitude
        self.longitude = waypoint.coordinate.longitude
        self.name = waypoint.name
        self.address = waypoint.address
    }

    var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }

    var waypoint: RouteWaypoint {
        RouteWaypoint(coordinate: coordinate, name: name, address: address)
    }
}

struct SavedCustomRoute: Codable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let points: [SavedCustomRoutePoint]
    let coordinateMode: FixedCoordinateMode
    let speedKilometresPerHour: Double
    let updatedAt: Date
    let routingStyle: CustomRouteRoutingStyle
    let routedPoints: [SavedCustomRoutePoint]?

    private enum CodingKeys: String, CodingKey {
        case id, name, points, coordinateMode, speedKilometresPerHour, updatedAt, routingStyle, routedPoints
    }

    init(
        id: UUID = UUID(),
        name: String,
        points: [SavedCustomRoutePoint],
        coordinateMode: FixedCoordinateMode,
        speedKilometresPerHour: Double,
        updatedAt: Date = .now,
        routingStyle: CustomRouteRoutingStyle = .straightLine,
        routedPoints: [SavedCustomRoutePoint]? = nil
    ) {
        self.id = id
        self.name = name
        self.points = points
        self.coordinateMode = coordinateMode
        self.speedKilometresPerHour = speedKilometresPerHour.isFinite
            ? min(max(speedKilometresPerHour, 0.1), 240)
            : 5
        self.updatedAt = updatedAt
        self.routingStyle = routingStyle
        self.routedPoints = routedPoints
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        points = try container.decode([SavedCustomRoutePoint].self, forKey: .points)
        coordinateMode = try container.decode(FixedCoordinateMode.self, forKey: .coordinateMode)
        let decodedSpeed = try container.decode(Double.self, forKey: .speedKilometresPerHour)
        speedKilometresPerHour = decodedSpeed.isFinite ? min(max(decodedSpeed, 0.1), 240) : 5
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        routingStyle = try container.decodeIfPresent(CustomRouteRoutingStyle.self, forKey: .routingStyle) ?? .straightLine
        routedPoints = try container.decodeIfPresent([SavedCustomRoutePoint].self, forKey: .routedPoints)
    }

    var coordinates: [CLLocationCoordinate2D] {
        points.map(\.coordinate)
    }

    var routeCoordinates: [CLLocationCoordinate2D] {
        if let routedPoints, routedPoints.count >= 2 {
            return routedPoints.map(\.coordinate)
        }
        return coordinates
    }

    var waypoints: [RouteWaypoint] {
        points.map(\.waypoint)
    }

    /// Deterministic geometry + coordinate mode key so favouriting and history
    /// deduplication match the same route across restarts and renames.
    var contentFingerprint: String {
        let pointKeys = points.map {
            String(
                format: "%.6f,%.6f",
                locale: Locale(identifier: "en_US_POSIX"),
                $0.latitude,
                $0.longitude
            )
        }
        let base = "\(coordinateMode.rawValue)|\(pointKeys.joined(separator: ";"))"
        return routingStyle == .straightLine ? base : "\(base)|\(routingStyle.rawValue)"
    }

    func renamed(to proposedName: String) -> Self {
        Self(
            id: id,
            name: proposedName,
            points: points,
            coordinateMode: coordinateMode,
            speedKilometresPerHour: speedKilometresPerHour,
            updatedAt: updatedAt,
            routingStyle: routingStyle,
            routedPoints: routedPoints
        )
    }

    func withUpdatedMetadata(speedKilometresPerHour: Double, updatedAt: Date = .now) -> Self {
        Self(
            id: id,
            name: name,
            points: points,
            coordinateMode: coordinateMode,
            speedKilometresPerHour: speedKilometresPerHour,
            updatedAt: updatedAt,
            routingStyle: routingStyle,
            routedPoints: routedPoints
        )
    }

    static func defaultName(from waypoints: [RouteWaypoint]) -> String {
        let start = waypoints.first?.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = waypoints.last?.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let genericNames: Set<String> = ["Map point", "地图选点", "Dropped Pin", "Entered Location", "坐标位置"]

        let usableStart = start.flatMap { !$0.isEmpty && !genericNames.contains($0) ? $0 : nil }
        let usableEnd = end.flatMap { !$0.isEmpty && !genericNames.contains($0) ? $0 : nil }

        if let usableStart, let usableEnd, usableStart != usableEnd {
            return "\(usableStart) → \(usableEnd)"
        }
        if let usableEnd {
            return usableEnd
        }
        if let usableStart {
            return usableStart
        }
        return String(localized: "Custom route")
    }
}

/// Portable JSON backup of saved places and custom routes.
/// Strictly excludes MFi credentials, pairing records, history, and real locations.
struct WrapPinLibraryBackup: Codable, Sendable {
    static let currentVersion = 1

    let version: Int
    let exportedAt: Date
    let favourites: [LocationTarget]
    let favouriteCustomRoutes: [SavedCustomRoute]

    init(
        version: Int = currentVersion,
        exportedAt: Date = .now,
        favourites: [LocationTarget],
        favouriteCustomRoutes: [SavedCustomRoute]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.favourites = favourites
        self.favouriteCustomRoutes = favouriteCustomRoutes
    }
}

struct LibraryBackupImportSummary: Equatable, Sendable {
    let addedPlaces: Int
    let skippedPlaces: Int
    let addedRoutes: Int
    let skippedRoutes: Int
}

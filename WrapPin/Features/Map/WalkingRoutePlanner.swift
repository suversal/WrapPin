import CoreLocation
import MapKit
import Observation

enum RouteMode: String, Codable, CaseIterable, Identifiable {
    case walking
    case driving

    var id: Self { self }
    var transportType: MKDirectionsTransportType {
        self == .walking ? .walking : .automobile
    }
    var title: String {
        self == .walking ? String(localized: "Walking route") : String(localized: "Driving route")
    }
    var symbol: String { self == .walking ? "figure.walk" : "car.fill" }
}

@MainActor
@Observable
final class WalkingRoutePlanner {
    /// The suggested route first, then up to two alternatives.
    private(set) var routes: [SimulationRoute] = []
    private(set) var selectedRouteIndex = 0
    private(set) var destination: LocationTarget?
    private(set) var mode: RouteMode = .walking
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    @ObservationIgnored
    private var directions: MKDirections?

    private static let maximumRouteCount = 3

    var route: SimulationRoute? {
        routes.indices.contains(selectedRouteIndex) ? routes[selectedRouteIndex] : nil
    }

    func preview(
        to target: LocationTarget,
        from source: LocationTarget? = nil,
        mode: RouteMode = .walking,
        includingAlternatives: Bool = true
    ) async -> SimulationRoute? {
        directions?.cancel()
        routes = []
        selectedRouteIndex = 0
        destination = target
        self.mode = mode
        errorMessage = nil
        isLoading = true

        let request = MKDirections.Request()
        if let source {
            request.source = MapKitCompatibility.mapItem(at: source.coordinate)
        } else {
            request.source = .forCurrentLocation()
        }
        request.destination = MapKitCompatibility.mapItem(at: target.coordinate)
        request.transportType = mode.transportType
        request.requestsAlternateRoutes = includingAlternatives

        let calculation = MKDirections(request: request)
        directions = calculation

        defer {
            if directions === calculation {
                directions = nil
                isLoading = false
            }
        }

        do {
            let response = try await calculation.calculate()
            guard directions === calculation else { return nil }
            guard let preferredRoute = response.routes.first else {
                errorMessage = mode == .walking
                    ? String(localized: "No walking route was found for this destination.")
                    : String(localized: "No driving route was found for this destination.")
                return nil
            }

            routes = response.routes.prefix(Self.maximumRouteCount).map { SimulationRoute($0) }
            return SimulationRoute(preferredRoute)
        } catch is CancellationError {
            return nil
        } catch {
            guard directions === calculation else { return nil }
            errorMessage = mode == .walking
                ? String(localized: "Walking directions are unavailable. Check Location access and your internet connection, then try again.")
                : String(localized: "Driving directions are unavailable. Check Location access and your internet connection, then try again.")
            return nil
        }
    }

    @discardableResult
    func previewCustomRoute(coordinates: [CLLocationCoordinate2D], name: String, mode: RouteMode = .walking) throws -> SimulationRoute {
        let route = try SimulationRoute(coordinates: coordinates, name: name)
        let end = coordinates.last!
        clear()
        routes = [route]
        self.mode = mode
        destination = LocationTarget(name: name, subtitle: String(localized: "Custom route destination"),
                                     latitude: end.latitude, longitude: end.longitude)
        return route
    }

    @discardableResult
    func previewCustomRoutes(
        _ customRoutes: [SimulationRoute],
        destinationCoordinate: CLLocationCoordinate2D,
        name: String,
        mode: RouteMode = .walking
    ) -> SimulationRoute? {
        guard let preferred = customRoutes.first else { return nil }
        clear()
        routes = Array(customRoutes.prefix(Self.maximumRouteCount))
        self.mode = mode
        destination = LocationTarget(
            name: name,
            subtitle: String(localized: "Custom route destination"),
            latitude: destinationCoordinate.latitude,
            longitude: destinationCoordinate.longitude
        )
        return preferred
    }

    static func calculateCustomRoadRoutes(
        through coordinates: [CLLocationCoordinate2D],
        mode: RouteMode,
        name: String
    ) async throws -> [SimulationRoute] {
        guard coordinates.count >= 2 else {
            throw CustomRoadRoutingError.insufficientPoints
        }
        guard coordinates.count <= CustomRouteRoutingStyle.maximumRoadWaypointCount else {
            throw CustomRoadRoutingError.tooManyWaypoints(CustomRouteRoutingStyle.maximumRoadWaypointCount)
        }

        if coordinates.count == 2 {
            let request = MKDirections.Request()
            request.source = MapKitCompatibility.mapItem(at: coordinates[0])
            request.destination = MapKitCompatibility.mapItem(at: coordinates[1])
            request.transportType = mode.transportType
            request.requestsAlternateRoutes = true

            let response = try await MKDirections(request: request).calculate()
            guard !response.routes.isEmpty else {
                throw CustomRoadRoutingError.noRouteFound(mode)
            }
            return response.routes.prefix(Self.maximumRouteCount).map {
                SimulationRoute($0, isCustom: true)
            }
        }

        var combined: [CLLocationCoordinate2D] = []
        for index in 0..<(coordinates.count - 1) {
            try Task.checkCancellation()
            let request = MKDirections.Request()
            request.source = MapKitCompatibility.mapItem(at: coordinates[index])
            request.destination = MapKitCompatibility.mapItem(at: coordinates[index + 1])
            request.transportType = mode.transportType
            request.requestsAlternateRoutes = false

            let response = try await MKDirections(request: request).calculate()
            guard let segment = response.routes.first else {
                throw CustomRoadRoutingError.noRouteFound(mode)
            }
            let points = segment.polyline.points()
            let count = segment.polyline.pointCount
            for i in 0..<count {
                let coord = points[i].coordinate
                if let last = combined.last,
                   abs(last.latitude - coord.latitude) < 1e-7,
                   abs(last.longitude - coord.longitude) < 1e-7 {
                    continue
                }
                combined.append(coord)
            }
        }

        let bounded = downsampleIfNeeded(combined, limit: GPXRouteParser.maximumPointCount)
        return [try SimulationRoute(coordinates: bounded, name: name)]
    }

    static func downsampleIfNeeded(
        _ coordinates: [CLLocationCoordinate2D],
        limit: Int
    ) -> [CLLocationCoordinate2D] {
        guard coordinates.count > limit, limit >= 2 else { return coordinates }
        var result: [CLLocationCoordinate2D] = []
        result.reserveCapacity(limit)
        let lastIndex = coordinates.count - 1
        let step = Double(lastIndex) / Double(limit - 1)
        for i in 0..<(limit - 1) {
            result.append(coordinates[Int((Double(i) * step).rounded())])
        }
        result.append(coordinates[lastIndex])
        return result
    }

    func clear() {
        directions?.cancel()
        directions = nil
        routes = []
        selectedRouteIndex = 0
        destination = nil
        mode = .walking
        isLoading = false
        errorMessage = nil
    }

    @discardableResult
    func selectRoute(at index: Int) -> SimulationRoute? {
        guard routes.indices.contains(index) else { return nil }
        selectedRouteIndex = index
        return routes[index]
    }

    /// Once a route is in use the other suggestions no longer apply.
    func discardAlternativeRoutes() {
        guard let route, routes.count > 1 else { return }
        routes = [route]
        selectedRouteIndex = 0
    }

    func retargetExistingRoute(to target: LocationTarget) {
        guard route != nil else { return }
        discardAlternativeRoutes()
        destination = target
        errorMessage = nil
    }
}

enum CustomRoadRoutingError: LocalizedError {
    case insufficientPoints
    case tooManyWaypoints(Int)
    case noRouteFound(RouteMode)

    var errorDescription: String? {
        switch self {
        case .insufficientPoints:
            String(localized: "Choose at least two different route points to preview.")
        case .tooManyWaypoints(let limit):
            String(
                format: NSLocalizedString(
                    "Road routing supports up to %lld waypoints. Switch to Straight line for longer tracks.",
                    comment: ""
                ),
                limit
            )
        case .noRouteFound(let mode):
            mode == .walking
                ? String(localized: "No walking route was found for this destination.")
                : String(localized: "No driving route was found for this destination.")
        }
    }
}

extension CustomRouteRoutingStyle {
    var roadMode: RouteMode? {
        switch self {
        case .straightLine: nil
        case .walkingRoads: .walking
        case .drivingRoads: .driving
        }
    }
}

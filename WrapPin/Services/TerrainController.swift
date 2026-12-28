import Foundation
import Observation

@MainActor @Observable
final class TerrainController {
    private enum Source: Equatable {
        case point(SimulationCoordinates)
        case route(UUID)
    }
    @ObservationIgnored private var source: Source?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var profile: TerrainProfile?
    @ObservationIgnored private var reversed = false
    private(set) var metres: Double?
    private(set) var unavailable = false

    func refresh(_ model: AppModel) {
        let route = model.routeController
        var next: Source?
        if model.terrainEnabled, (model.fixedAltitude == nil || model.locationMethod != .accessoryGPS), case .active = model.deviceSession.phase, !model.isRestoringInterruptedSession {
            // At an endpoint the recovery record briefly becomes fixed. Keep
            // the route profile across that boundary, including reversed legs.
            if let route, model.isRunningRouteSession || route.repeatingAtEndpoint {
                next = .route(route.geometryID)
            } else if let point = model.deviceSession.activeSimulationCoordinates {
                next = .point(point)
            }
        }
        guard source != next else { apply(model); return }
        source = next
        task?.cancel()
        profile = nil
        unavailable = false
        apply(model)
        guard let next else { return }
        let points: [SimulationCoordinates]
        switch next {
        case .point(let point): points = [point]
        case .route:
            guard let route else { return }
            reversed = route.isReversed
            let count = Int(min(23, max(1, ceil(route.totalDistance / 100))))
            points = (0...count).compactMap { index in
                guard let c = route.coordinate(at: route.totalDistance * Double(index) / Double(count)) else { return nil }
                return FixedCoordinateTransform.coordinates(for: LocationTarget(name: "", subtitle: "",
                    latitude: c.latitude, longitude: c.longitude), mode: route.coordinateMode)
            }
        }
        task = Task { [weak self, weak model] in
            do {
                // Wait for a stationary joystick before requesting another point.
                try await Task.sleep(for: .seconds(1.5))
                let result = try await TerrainProfile.fetch(points)
                guard !Task.isCancelled, let self, let model, self.source == next else { return }
                self.profile = result
                self.apply(model)
            } catch {
                if !Task.isCancelled { self?.unavailable = true }
            }
        }
    }

    func apply(_ model: AppModel) {
        let route = model.routeController
        let progress = route?.progress ?? 0
        let manual = model.locationMethod == .accessoryGPS ? model.fixedAltitude : nil
        metres = manual.map { Double($0) } ?? profile?.elevation(at: route?.isReversed == reversed ? progress : 1 - progress)
#if os(iOS) && !targetEnvironment(simulator)
        model.deviceSession.accessorySession?.terrainElevation = metres
#endif
    }
}

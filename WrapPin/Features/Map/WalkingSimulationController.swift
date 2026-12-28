import CoreLocation
import Foundation
import MapKit
import Observation

enum WalkingPace: Double, CaseIterable, Identifiable {
    case relaxed = 1.0
    case normal = 1.4
    case brisk = 1.8

    var id: Self { self }

    var title: String {
        switch self {
        case .relaxed: String(localized: "Relaxed")
        case .normal: String(localized: "Normal")
        case .brisk: String(localized: "Brisk")
        }
    }

    var metresPerSecond: Double { rawValue }
}

enum WalkingSimulationPhase: Equatable {
    case idle
    case preparing
    case walking
    case paused
    case arrived
    case stopping
    case failed(String)
}

@MainActor
@Observable
final class WalkingSimulationController {
    private(set) var phase: WalkingSimulationPhase = .idle
    private(set) var currentCoordinate: CLLocationCoordinate2D?
    private(set) var distanceTravelled: CLLocationDistance = 0
    private(set) var totalDistance: CLLocationDistance = 0
    var startFraction = 0.0
    var slowsForTurns = false
    var smoothSpeed = false
    enum Playback: String, CaseIterable {
        case once, roundTrip, shuttle, circuit
        var title: String {
            switch self {
            case .once: String(localized: "One way")
            case .roundTrip: String(localized: "Round trip once")
            case .shuttle: String(localized: "Repeat back and forth")
            case .circuit: String(localized: "Repeat closed loop")
            }
        }
    }
    var playback: Playback = .once
    var isClosedRoute: Bool {
        guard let first = routePoints.first, let last = routePoints.last else { return false }
        return first.distance(to: last) <= 0.01
    }
    var repeatsRoute: Bool {
        get { playback != .once }
        set { playback = newValue ? (isClosedRoute ? .circuit : .shuttle) : .once }
    }
    private var continuesAfterLeg: Bool {
        switch playback {
        case .once: false
        case .roundTrip: completedLegs == 0
        case .shuttle: true
        case .circuit: isClosedRoute
        }
    }
    private(set) var completedLegs = 0
    private(set) var speedNow = 0.0
    private(set) var geometryID = UUID()
    private(set) var isReversed = false
    private var confirmedDistance = 0.0
    var confirmedProgress: Double {
        totalDistance > 0 ? min(1, max(0, confirmedDistance / totalDistance)) : 0
    }

    var repeatingAtEndpoint: Bool {
        continuesAfterLeg && (phase == .walking || phase == .paused) && distanceTravelled >= totalDistance
    }
    private var pauseOnStart = false
    private var bends: [(distance: Double, factor: Double)] = []
    var routeCoordinates: [CLLocationCoordinate2D] { routePoints.map(\.coordinate) }
    var initialDistance: Double { totalDistance * min(0.99, max(0, startFraction)) }
    var pace: WalkingPace = .normal
    var customWalkingSpeedKilometresPerHour: Double?
    private(set) var mode: RouteMode = .walking
    private(set) var coordinateMode: FixedCoordinateMode = .wgs84
    var drivingSpeedKilometresPerHour: Double = 80

    @ObservationIgnored
    private var routePoints: [MKMapPoint] = []
    @ObservationIgnored
    private var isCustomRoute = false
    @ObservationIgnored
    private var cumulativeDistances: [CLLocationDistance] = []
    @ObservationIgnored
    private(set) var destination: LocationTarget?
    @ObservationIgnored
    private var routeStart: LocationTarget?
    @ObservationIgnored
    private var movementTask: Task<Void, Never>?

    var progress: Double {
        guard totalDistance > 0 else { return 0 }
        return min(max(distanceTravelled / totalDistance, 0), 1)
    }

    var remainingDistance: CLLocationDistance {
        max(totalDistance - (phase == .idle ? initialDistance : distanceTravelled), 0)
    }

    var remainingDuration: TimeInterval {
        remainingDistance / speedMetresPerSecond
    }

    var customRouteSpeedKilometresPerHour: Double {
        get { customWalkingSpeedKilometresPerHour ?? 5 }
        set { customWalkingSpeedKilometresPerHour = newValue.isFinite ? min(max(newValue, 0.1), 240) : 5 }
    }

    var speedMetresPerSecond: Double {
        if isCustomRoute {
            let speed = customRouteSpeedKilometresPerHour
            return (speed.isFinite ? min(max(speed, 0.1), 240) : 5) / 3.6
        }
        if mode == .walking {
            guard let customWalkingSpeedKilometresPerHour,
                  customWalkingSpeedKilometresPerHour.isFinite else { return pace.metresPerSecond }
            return min(max(customWalkingSpeedKilometresPerHour, 1), 12) / 3.6
        }
        return drivingSpeedKilometresPerHour / 3.6
    }

    var locksDestination: Bool {
        switch phase {
        case .preparing, .walking, .paused, .arrived, .stopping:
            true
        case .idle, .failed:
            false
        }
    }

    func prepare(
        route: SimulationRoute,
        destination: LocationTarget,
        mode: RouteMode = .walking,
        coordinateMode: FixedCoordinateMode,
        startName: String? = nil
    ) {
        movementTask?.cancel()
        movementTask = nil
        repeatsRoute = false
        self.mode = mode
        self.coordinateMode = coordinateMode

        if isCustomRoute && !route.isCustom { customWalkingSpeedKilometresPerHour = nil }
        isCustomRoute = route.isCustom
        routePoints = route.mapPoints
        cumulativeDistances = cumulativeDistanceValues(for: routePoints)
        totalDistance = cumulativeDistances.last ?? route.distance
        isReversed = false
        resetLeg()
        rebuildBends()
        distanceTravelled = 0
        currentCoordinate = nil
        self.destination = destination
        if let startCoordinate = routePoints.first?.coordinate {
            routeStart = LocationTarget(
                name: startName ?? String(localized: "Route Start"),
                subtitle: String(
                    format: NSLocalizedString("Starting point for %@", comment: ""),
                    destination.name
                ),
                latitude: startCoordinate.latitude,
                longitude: startCoordinate.longitude
            )
        } else {
            routeStart = nil
        }
        phase = routePoints.count >= 2
            ? .idle
            : .failed(String(localized: "This route does not contain enough detail to simulate movement."))
    }

    func prepareReturnTrip() -> LocationTarget? {
        guard
            (mode == .walking || isCustomRoute),
            phase == .arrived,
            let returnDestination = routeStart,
            let previousDestination = destination,
            routePoints.count >= 2
        else { return nil }

        movementTask?.cancel()
        movementTask = nil
        playback = .once
        routePoints.reverse()
        isReversed.toggle()
        cumulativeDistances = cumulativeDistanceValues(for: routePoints)
        totalDistance = cumulativeDistances.last ?? totalDistance
        resetLeg()
        rebuildBends()
        distanceTravelled = 0
        currentCoordinate = nil
        destination = returnDestination
        routeStart = previousDestination
        phase = .idle
        return returnDestination
    }

    func start(using appModel: AppModel) async {
        guard
            !routePoints.isEmpty,
            let destination,
            phase == .idle || isFailed
        else { return }
        guard appModel.locationMethodIsReady else {
            phase = .failed(String(localized: "Pair this iPhone before starting a route session."))
            return
        }

        movementTask?.cancel()
        pauseOnStart = false
        distanceTravelled = initialDistance
        confirmedDistance = distanceTravelled
        speedNow = 0
        guard let initial = coordinate(at: distanceTravelled) else { return }
        currentCoordinate = initial
        phase = .preparing

        await appModel.startRouteLocationSession(
            at: movementTarget(at: initial, destination: destination),
            destination: destination,
            mode: mode,
            coordinateMode: coordinateMode,
            speedMetresPerSecond: speedMetresPerSecond,
            customRoutePoints: isCustomRoute ? routePoints.map {
                SavedRoutePoint(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
            } : nil,
            nextPointIndex: nextPointIndex
        )

        if case .idle = appModel.deviceSession.phase, phase == .preparing {
            phase = .failed(String(localized: "WrapPin could not start the route session."))
        }
    }

    func togglePause() {
        switch phase {
        case .walking:
            speedNow = 0
            phase = .paused
        case .paused:
            phase = .walking
        case .idle, .preparing, .arrived, .stopping, .failed:
            break
        }
    }

    func stop(using deviceSession: LocalDeviceSessionCoordinator) {
        guard locksDestination || isFailed else { return }
        movementTask?.cancel()
        movementTask = nil

        if case .idle = deviceSession.phase {
            currentCoordinate = nil
            distanceTravelled = 0
            phase = .idle
            return
        }

        phase = .stopping
        deviceSession.stop()
    }

    func handleDeviceSessionPhase(
        _ devicePhase: DeviceSessionPhase,
        deviceSession: LocalDeviceSessionCoordinator,
        appModel: AppModel
    ) {
        switch devicePhase {
        case .active:
            guard phase == .preparing else { return }
            phase = pauseOnStart ? .paused : .walking
            pauseOnStart = false
            beginMovement(using: deviceSession, appModel: appModel)

        case .stopping:
            if locksDestination || isFailed {
                movementTask?.cancel()
                movementTask = nil
                phase = .stopping
            }

        case .idle:
            guard phase == .stopping || phase == .preparing else { return }
            movementTask?.cancel()
            movementTask = nil
            currentCoordinate = nil
            distanceTravelled = 0
            phase = .idle

        case .failed(let message):
            guard locksDestination || phase == .preparing else { return }
            movementTask?.cancel()
            movementTask = nil
            currentCoordinate = nil
            phase = .failed(message)

        case .openingLocalDevVPN, .discovering, .connecting:
            break
        }
    }

    func reset() {
        movementTask?.cancel()
        movementTask = nil
        resetLeg()
        repeatsRoute = false
        bends = []
        routePoints = []
        cumulativeDistances = []
        destination = nil
        routeStart = nil
        currentCoordinate = nil
        distanceTravelled = 0
        totalDistance = 0
        phase = .idle
    }

    private var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }

    private func resetLeg() {
        startFraction = 0
        completedLegs = 0
        confirmedDistance = 0
        speedNow = 0
        pauseOnStart = false
        geometryID = UUID()
    }

    private var nextPointIndex: Int {
        cumulativeDistances.partitionIndex(after: distanceTravelled)
    }

    func prepareForSwitch() {
        guard phase == .walking || phase == .paused else { return }
        movementTask?.cancel()
        pauseOnStart = phase == .paused
        distanceTravelled = confirmedDistance
        currentCoordinate = coordinate(at: confirmedDistance)
        speedNow = 0
        phase = .preparing
    }

    private func rebuildBends() {
        bends = []
        guard routePoints.count > 2 else { return }
        for i in 1..<(routePoints.count - 1) {
            let a = routePoints[i - 1], b = routePoints[i], c = routePoints[i + 1]
            let u = atan2(b.y - a.y, b.x - a.x), v = atan2(c.y - b.y, c.x - b.x)
            let angle = acos(min(1, max(-1, cos(v - u))))
            if angle > .pi / 8 {
                bends.append((cumulativeDistances[i], max(0.18, 1 - 1.15 * angle / .pi)))
            }
        }
    }

    // Use a braking envelope before each corner and small integration steps
    // so a one-second GPS update cannot skip a nearby sharp turn.
    func movementStep(elapsed: Double) -> Double {
        let cruise = speedMetresPerSecond
        let acceleration = cruise > 4 ? 2.5 : 0.8
        let braking = acceleration * 1.5
        var distance = distanceTravelled
        var time = min(3, elapsed)
        while time > 0, distance < totalDistance {
            let step = min(time, 0.1)
            time -= step
            var limit = cruise
            if slowsForTurns {
                // Binary search avoids re-scanning the travelled part of a long GPX file.
                var first = 0, last = bends.count
                while first < last {
                    let mid = (first + last) / 2
                    if bends[mid].distance < distance - cruise { first = mid + 1 } else { last = mid }
                }
                for bend in bends[first...] {
                    let gap = bend.distance - distance
                    if gap > max(cruise * 2, cruise * cruise / (2 * braking)) { break }
                    let cornerSpeed = cruise * bend.factor
                    let approach = max(0, abs(gap) - cruise * 0.25)
                    limit = min(limit, sqrt(cornerSpeed * cornerSpeed + 2 * braking * approach),
                                cornerSpeed + approach * 0.5)
                }
            }
            if smoothSpeed {
                limit = min(limit, sqrt(2 * braking * (totalDistance - distance)))
                speedNow = min(speedNow + acceleration * step, max(speedNow - braking * step, limit))
            } else {
                speedNow = limit
            }
            distance = min(totalDistance, distance + speedNow * step)
        }
        return distance
    }

    private func finishLeg(using appModel: AppModel) -> Bool {
        speedNow = 0
        let continues = continuesAfterLeg
        completedLegs += 1
        currentCoordinate = destination?.coordinate
        guard continues, let start = routeStart, let end = destination else {
            phase = .arrived
            return true
        }
        if playback != .circuit {
            routePoints.reverse()
            isReversed.toggle()
            destination = start
            routeStart = end
            cumulativeDistances = cumulativeDistanceValues(for: routePoints)
            totalDistance = cumulativeDistances.last ?? totalDistance
            rebuildBends()
        }
        distanceTravelled = 0
        confirmedDistance = 0
        startFraction = 0
        currentCoordinate = routePoints.first?.coordinate
#if os(iOS)
        appModel.beginRepeatedLeg(from: end, to: destination ?? end, mode: mode,
            coordinateMode: coordinateMode, speed: speedMetresPerSecond,
            points: isCustomRoute ? routeCoordinates.map {
                SavedRoutePoint(latitude: $0.latitude, longitude: $0.longitude)
            } : nil)
#endif
        return false
    }

    private func beginMovement(using deviceSession: LocalDeviceSessionCoordinator, appModel: AppModel) {
        movementTask?.cancel()
        movementTask = Task { @MainActor [weak self, weak deviceSession, weak appModel] in
            var lastTick = ProcessInfo.processInfo.systemUptime
#if os(iOS) && !targetEnvironment(simulator)
            var awaitingArrival = false
#endif

            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self, let deviceSession, let appModel else { return }

                let now = ProcessInfo.processInfo.systemUptime
                let elapsed = now - lastTick
                lastTick = now

                if self.phase == .paused {
                    continue
                }
                // Preserve the route point while the device channel is rebuilt;
                // elapsed reconnect time must not jump the route forward.
                if deviceSession.isReconnecting { self.speedNow = 0; continue }
                guard self.phase == .walking, let destination = self.destination else { return }
                guard case .active = deviceSession.phase else { continue }
#if os(iOS) && !targetEnvironment(simulator)
                // A suspended task must not fast-forward through unreported points.
                if elapsed > 3, deviceSession.accessorySession != nil { continue }
                if awaitingArrival {
                    awaitingArrival = false
                    if self.finishLeg(using: appModel) { return }
                    continue
                }
#endif

                self.distanceTravelled = self.movementStep(elapsed: elapsed)
                let submittedDistance = self.distanceTravelled
#if os(iOS)
                appModel.terrain.apply(appModel)
#endif

                guard let coordinate = self.coordinate(at: self.distanceTravelled) else {
                    self.phase = .failed(String(localized: "WrapPin could not follow this route."))
                    return
                }

                self.currentCoordinate = coordinate
                let reachedDestination = self.distanceTravelled >= self.totalDistance
                let target = reachedDestination
                    ? destination
                    : self.movementTarget(at: coordinate, destination: destination)

                // Keep MapKit's route untouched for drawing and progress. Only
                // transform the coordinate sent through LocationSimulation.
                let simulationCoordinates = FixedCoordinateTransform.coordinates(
                    for: target,
                    mode: self.coordinateMode
                )
                let nextIndex = self.isCustomRoute ? self.nextPointIndex : nil
#if os(iOS) && !targetEnvironment(simulator)
                if deviceSession.updateAccessoryRoute(
                    to: target, coordinates: simulationCoordinates, arriving: reachedDestination,
                    onConfirmed: { [weak self, weak appModel] in
                        self?.confirmedDistance = submittedDistance
                        if let nextIndex {
                            appModel?.recordCustomRouteProgress(nextPointIndex: nextIndex, at: target)
                        }
                    }
                ) {
                    awaitingArrival = reachedDestination
                    continue
                }
#endif
                guard deviceSession.updateLocation(
                    target,
                    simulationCoordinates: simulationCoordinates
                ) == .updated else {
                    self.phase = .failed(String(localized: "The active location session ended before the route finished."))
                    return
                }

                if let nextIndex {
                    appModel.recordCustomRouteProgress(nextPointIndex: nextIndex, at: target)
                }

                self.confirmedDistance = submittedDistance
                if reachedDestination, self.finishLeg(using: appModel) { return }
            }
        }
    }

    private func cumulativeDistanceValues(for points: [MKMapPoint]) -> [CLLocationDistance] {
        guard !points.isEmpty else { return [] }

        var values: [CLLocationDistance] = [0]
        values.reserveCapacity(points.count)
        for index in 1..<points.count {
            values.append(
                values[index - 1] + points[index - 1].distance(to: points[index])
            )
        }
        return values
    }

    func coordinate(at distance: CLLocationDistance) -> CLLocationCoordinate2D? {
        guard let first = routePoints.first else { return nil }
        guard routePoints.count > 1, totalDistance > 0 else { return first.coordinate }
        if distance <= 0 { return first.coordinate }
        if distance >= totalDistance { return routePoints.last?.coordinate }

        var lower = 1
        var upper = cumulativeDistances.count - 1
        while lower < upper {
            let middle = (lower + upper) / 2
            if cumulativeDistances[middle] < distance {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        let upperIndex = lower
        let lowerIndex = max(upperIndex - 1, 0)
        let lowerDistance = cumulativeDistances[lowerIndex]
        let upperDistance = cumulativeDistances[upperIndex]
        let segmentLength = upperDistance - lowerDistance
        guard segmentLength > 0 else { return routePoints[upperIndex].coordinate }

        let fraction = (distance - lowerDistance) / segmentLength
        let start = routePoints[lowerIndex]
        let end = routePoints[upperIndex]
        return MKMapPoint(
            x: start.x + ((end.x - start.x) * fraction),
            y: start.y + ((end.y - start.y) * fraction)
        ).coordinate
    }

    private func movementTarget(
        at coordinate: CLLocationCoordinate2D,
        destination: LocationTarget
    ) -> LocationTarget {
        LocationTarget(
            name: String(
                format: NSLocalizedString(mode == .walking ? "Walking to %@" : "Driving to %@", comment: ""),
                destination.name
            ),
            subtitle: String(
                format: NSLocalizedString("%lld%% complete", comment: ""),
                Int((progress * 100).rounded())
            ),
            latitude: coordinate.latitude,
            longitude: coordinate.longitude
        )
    }
}


private extension Array where Element == Double {
    func partitionIndex(after value: Double) -> Int {
        var low = 0, high = count
        while low < high {
            let mid = (low + high) / 2
            if self[mid] <= value { low = mid + 1 } else { high = mid }
        }
        return low
    }
}

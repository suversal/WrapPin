import CoreLocation
import Foundation
import MapKit

// Compile with the production planner, controller, GPX parser, route geometry,
// MapKitCompatibility, recovery model, coordinate transform and LocationTarget. Only the device
// transport is replaced, so these checks never contact a device or server.
enum TestPairingStatus { case paired, notPaired }
enum DeviceSessionPhase: Equatable {
    case idle, active, stopping, openingLocalDevVPN, discovering, connecting, failed(String)
}
@MainActor
final class LocalDeviceSessionCoordinator {
    enum UpdateResult { case updated }
    var phase: DeviceSessionPhase = .idle
    var isReconnecting = false
    var updates: [SimulationCoordinates] = []
    func updateLocation(_ target: LocationTarget, simulationCoordinates: SimulationCoordinates) -> UpdateResult {
        updates.append(simulationCoordinates)
        return .updated
    }
    func stop() { phase = .stopping }
}
@MainActor
final class AppModel {
    var pairingStatus = TestPairingStatus.paired
    var locationMethodIsReady: Bool { pairingStatus == .paired }
    let deviceSession = LocalDeviceSessionCoordinator()
    var savedPoints: [SavedRoutePoint]?
    var nextPointIndex: Int?
    var capturedMode: RouteMode?
    var capturedSpeed: Double?
    func startRouteLocationSession(at: LocationTarget, destination: LocationTarget, mode: RouteMode,
                                   coordinateMode: FixedCoordinateMode, speedMetresPerSecond: Double,
                                   customRoutePoints: [SavedRoutePoint]?, nextPointIndex: Int) async {
        self.nextPointIndex = nextPointIndex
        savedPoints = customRoutePoints
        capturedMode = mode
        capturedSpeed = speedMetresPerSecond
        deviceSession.phase = .active
    }
    func recordCustomRouteProgress(nextPointIndex: Int, at: LocationTarget) { self.nextPointIndex = nextPointIndex }
}

@main
struct CustomRouteChecks {
    static func parse(_ xml: String) throws -> [GPXRouteSegment] {
        try GPXRouteParser.parse(Data(xml.utf8))
    }
    static func expectFailure(_ operation: () throws -> Void) {
        do { try operation(); fatalError("Expected invalid route to fail") }
        catch { precondition(error is GPXRouteError) }
    }
    @MainActor
    static func main() async throws {
        let pointA = CLLocationCoordinate2D(latitude: 24.7, longitude: 46.7)
        let pointB = CLLocationCoordinate2D(latitude: 24.7001, longitude: 46.7)
        let pointC = CLLocationCoordinate2D(latitude: 24.7001, longitude: 46.7001)
        let route = try SimulationRoute(coordinates: [pointA, pointB, pointC], name: "Saudi test")
        precondition(route.isCustom && route.distance > 15 && route.distance < 30)
        expectFailure { _ = try SimulationRoute(coordinates: [pointA], name: "") }
        expectFailure { _ = try SimulationRoute(coordinates: [pointA, pointA], name: "") }
        expectFailure { _ = try SimulationRoute(coordinates: [pointA, .init(latitude: .nan, longitude: 0)], name: "") }
        let dateLine = try SimulationRoute(coordinates: [.init(latitude: 0, longitude: 179.999), .init(latitude: 0, longitude: -179.999)], name: "Date line")
        precondition(dateLine.distance > 200 && dateLine.distance < 250)
        precondition(abs(dateLine.mapPoints[1].x - dateLine.mapPoints[0].x) < 2000)
        precondition(dateLine.mapPoints.allSatisfy { CLLocationCoordinate2DIsValid($0.coordinate) })

        let track = "<gpx xmlns='http://www.topografix.com/GPX/1/1'><trk><trkseg><trkpt lat='24.7' lon='46.7'/><trkpt lat='24.8' lon='46.8'/></trkseg><trkseg><trkpt lat='25' lon='47'/><trkpt lat='26' lon='48'/></trkseg></trk></gpx>"
        let split = try parse(track)
        precondition(split.count == 2 && split[0].coordinates.count == 2 && split[1].coordinates[0].latitude == 25)
        let gpxRoute = try parse("<gpx><rte><rtept lat='0' lon='0'/><rtept lat='0' lon='1'/></rte></gpx>")
        precondition(gpxRoute.count == 1)
        expectFailure { _ = try parse("<gpx><trk><trkseg><trkpt lat='91' lon='0'/><trkpt lat='0' lon='0'/></trkseg></trk></gpx>") }
        expectFailure { _ = try parse("<gpx><wpt lat='0' lon='0'/><wpt lat='1' lon='1'/></gpx>") }
        expectFailure { _ = try parse("<gpx><trk>") }
        expectFailure { _ = try parse("<!DOCTYPE gpx [<!ENTITY x 'test'>]><gpx>&x;</gpx>") }
        expectFailure { _ = try parse("<!DOCTYPE gpx [<!ENTITY x SYSTEM 'file:///etc/passwd'>]><gpx>&x;</gpx>") }
        expectFailure { _ = try GPXRouteParser.parse(Data(repeating: 32, count: GPXRouteParser.maximumFileSize + 1)) }
        expectFailure { _ = try parse("<gpx><rte>" + String(repeating: "<rtept lat='0' lon='0'/>", count: GPXRouteParser.maximumPointCount + 1) + "</rte></gpx>") }
        let planner = WalkingRoutePlanner()
        _ = try planner.previewCustomRoute(coordinates: [pointA, pointB, pointC], name: "Test")
        precondition(planner.routes.count == 1 && planner.destination?.latitude == pointC.latitude)
        precondition(!planner.isLoading && planner.errorMessage == nil)

        let gpxData = try GPXRouteWriter.track([pointC, pointB, pointA].map {
            SimulationCoordinates(latitude: $0.latitude, longitude: $0.longitude)
        })
        let reversed = try GPXRouteParser.parse(gpxData)
        precondition(reversed.first?.coordinates.first?.longitude == pointC.longitude)
        precondition(reversed.first?.coordinates.last?.latitude == pointA.latitude)
        expectFailure { _ = try GPXRouteWriter.track([]) }
        expectFailure { _ = try GPXRouteWriter.track([.init(latitude: 99, longitude: 1), .init(latitude: 1, longitude: 1)]) }
        let advanced = WalkingSimulationController()
        let advancedModel = AppModel()
        advanced.prepare(route: route, destination: planner.destination!, coordinateMode: .wgs84)
        advanced.startFraction = 0.75
        advanced.customRouteSpeedKilometresPerHour = 36
        await advanced.start(using: advancedModel)
        precondition(advancedModel.nextPointIndex == 2 && abs(advanced.progress - 0.75) < 0.00001)
        precondition(advanced.currentCoordinate!.longitude > pointB.longitude)
        advanced.prepare(route: route, destination: planner.destination!, coordinateMode: .wgs84)
        precondition(advanced.startFraction == 0)
        let cruiseDistance = advanced.movementStep(elapsed: 1)
        advanced.slowsForTurns = true
        let turnDistance = advanced.movementStep(elapsed: 1)
        precondition(turnDistance < cruiseDistance && turnDistance > 0)
        advanced.prepare(route: route, destination: planner.destination!, coordinateMode: .wgs84)
        advanced.smoothSpeed = true
        let smoothDistance = advanced.movementStep(elapsed: 1)
        precondition(smoothDistance > 0 && smoothDistance < turnDistance)
        let simulation = WalkingSimulationController()
        let model = AppModel()
        let destination = planner.destination!
        simulation.prepare(route: route, destination: destination, coordinateMode: .wgs84)
        simulation.customWalkingSpeedKilometresPerHour = 5
        precondition(abs(simulation.speedMetresPerSecond - 5 / 3.6) < 0.00001)
        await simulation.start(using: model)
        precondition(model.savedPoints?.count == 3)
        simulation.handleDeviceSessionPhase(.active, deviceSession: model.deviceSession, appModel: model)
        try await Task.sleep(for: .milliseconds(1150))
        precondition(simulation.distanceTravelled > 0 && !model.deviceSession.updates.isEmpty)
        simulation.togglePause()
        let pausedDistance = simulation.distanceTravelled
        try await Task.sleep(for: .milliseconds(1100))
        precondition(simulation.distanceTravelled == pausedDistance)
        simulation.togglePause()
        model.deviceSession.isReconnecting = true
        try await Task.sleep(for: .milliseconds(1100))
        precondition(simulation.distanceTravelled == pausedDistance)
        model.deviceSession.isReconnecting = false
        try await Task.sleep(for: .milliseconds(1100))
        precondition(simulation.distanceTravelled > pausedDistance && model.nextPointIndex != nil)
        simulation.stop(using: model.deviceSession)
        precondition(simulation.phase == .stopping && model.deviceSession.phase == .stopping)
        simulation.handleDeviceSessionPhase(.idle, deviceSession: model.deviceSession, appModel: model)
        precondition(simulation.phase == .idle && simulation.currentCoordinate == nil)
        simulation.reset()

        // Custom geometry must preserve driving speeds above walking limits.
        let longEnd = CLLocationCoordinate2D(latitude: 24.8, longitude: 46.7)
        let drive = try planner.previewCustomRoute(coordinates: [pointA, longEnd], name: "Drive", mode: .driving)
        precondition(planner.mode == .driving)
        let driver = WalkingSimulationController()
        let driveModel = AppModel()
        driver.prepare(route: drive, destination: planner.destination!, mode: .driving, coordinateMode: .wgs84)
        driver.customRouteSpeedKilometresPerHour = 72
        precondition(abs(driver.speedMetresPerSecond - 20) < 0.00001)
        await driver.start(using: driveModel)
        precondition(driveModel.capturedMode == .driving && driveModel.capturedSpeed == 20)
        driver.handleDeviceSessionPhase(.active, deviceSession: driveModel.deviceSession, appModel: driveModel)
        try await Task.sleep(for: .milliseconds(1150))
        precondition(driver.distanceTravelled > 10 && driver.distanceTravelled < 50)
        driver.stop(using: driveModel.deviceSession)
        driver.customRouteSpeedKilometresPerHour = 0.1
        precondition(abs(driver.speedMetresPerSecond - 0.1 / 3.6) < 0.00001)
        driver.customRouteSpeedKilometresPerHour = 240
        precondition(abs(driver.speedMetresPerSecond - 240 / 3.6) < 0.00001)
        driver.customRouteSpeedKilometresPerHour = .nan
        precondition(driver.speedMetresPerSecond.isFinite)

        // A very short route reaches its exact final coordinate, then reverses locally.
        let tinyEnd = CLLocationCoordinate2D(latitude: 24.700002, longitude: 46.7)
        let tinyRoute = try SimulationRoute(coordinates: [pointA, tinyEnd], name: "Tiny")
        let tinyDestination = LocationTarget(name: "End", subtitle: "", latitude: tinyEnd.latitude, longitude: tinyEnd.longitude)
        simulation.prepare(route: tinyRoute, destination: tinyDestination, coordinateMode: .wgs84, startName: "Tiny start")
        await simulation.start(using: model)
        simulation.handleDeviceSessionPhase(.active, deviceSession: model.deviceSession, appModel: model)
        try await Task.sleep(for: .milliseconds(1100))
        precondition(simulation.phase == .arrived && simulation.currentCoordinate?.latitude == tinyEnd.latitude)
        let repeating = WalkingSimulationController()
        let loopModel = AppModel()
        repeating.prepare(route: tinyRoute, destination: tinyDestination, coordinateMode: .wgs84)
        repeating.repeatsRoute = true
        await repeating.start(using: loopModel)
        repeating.handleDeviceSessionPhase(.active, deviceSession: loopModel.deviceSession, appModel: loopModel)
        try await Task.sleep(for: .milliseconds(1150))
        precondition(repeating.phase == .walking && repeating.completedLegs == 1)
        precondition(repeating.isReversed)
        repeating.togglePause()
        repeating.prepareForSwitch()
        precondition(repeating.phase == .preparing)
        repeating.handleDeviceSessionPhase(.active, deviceSession: loopModel.deviceSession, appModel: loopModel)
        precondition(repeating.phase == .paused)
        repeating.stop(using: loopModel.deviceSession)
        let closed = try SimulationRoute(coordinates: [pointA, tinyEnd, pointA], name: "Closed")
        let loopStart = LocationTarget(name: "Closed", subtitle: "", latitude: pointA.latitude, longitude: pointA.longitude)
        repeating.prepare(route: closed, destination: loopStart, coordinateMode: .wgs84)
        precondition(!repeating.repeatsRoute)
        repeating.repeatsRoute = true
        await repeating.start(using: loopModel)
        repeating.handleDeviceSessionPhase(.active, deviceSession: loopModel.deviceSession, appModel: loopModel)
        try await Task.sleep(for: .milliseconds(1150))
        precondition(!repeating.isReversed && repeating.completedLegs == 1 && repeating.phase == .walking)
        repeating.stop(using: loopModel.deviceSession)
        repeating.prepare(route: tinyRoute, destination: tinyDestination, coordinateMode: .wgs84)
        repeating.playback = .roundTrip
        await repeating.start(using: loopModel)
        repeating.handleDeviceSessionPhase(.active, deviceSession: loopModel.deviceSession, appModel: loopModel)
        try await Task.sleep(for: .milliseconds(2450))
        precondition(repeating.phase == .arrived && repeating.completedLegs == 2 && repeating.isReversed)
        precondition(abs((repeating.currentCoordinate?.latitude ?? 0) - pointA.latitude) < 0.000001)
        print("Round trip returns to the original start and stops after two legs")
        let returnedStart = simulation.prepareReturnTrip()
        precondition(returnedStart?.name == "Tiny start")
        precondition(abs((returnedStart?.latitude ?? 0) - pointA.latitude) < 0.00000001)
        precondition(simulation.phase == .idle)
        simulation.reset()
        print("Custom routes: local geometry, date line, GPX segments, invalid input, bounds, movement, pause, reconnect, stop, arrival and return passed")
    }
}

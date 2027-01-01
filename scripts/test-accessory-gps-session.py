#!/usr/bin/env python3
"""Offline accessory session, route persistence, permission and cancellation regressions."""
from pathlib import Path
import runpy
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
fixture = runpy.run_path(str(root / 'scripts/test-location-continuity.py'))
services = root / 'WrapPin/Services'
app = (root / 'WrapPin/App/AppModel.swift').read_text()

def extract_member(source, marker):
    start = source.index(marker)
    depth = 0
    for end in range(source.index('{', start), len(source)):
        depth += (source[end] == '{') - (source[end] == '}')
        if not depth:
            return source[start:end + 1].replace('private func', 'func').replace('private var', 'var')
    raise AssertionError(marker)

model = r'''
    let locationMethod = LocationMethod.accessoryGPS
    static let activeSessionRecoveryKey = "test-route"
    let preferences = UserDefaults(suiteName: "gps-check-\(UUID().uuidString)")!
    var activeSessionRecovery: SessionRecoveryRecord?
    var lastRecoverySaveDate: Date?
    var isRestoringInterruptedSession = true
    var restorationWasCancelled = false
    func cancelPendingLocationPreparation() -> Bool { false }
'''
for marker in ['    func recordCustomRouteProgress(', '    private func persistActiveSessionRecovery(',
               '    func cancelInterruptedSessionRestoration()']:
    model += extract_member(app, marker) + '\n'
fakes = fixture['fakes'].replace('    func recordCustomRouteProgress(nextPointIndex: Int, at target: LocationTarget) {}', model)
# Exercise the card's actual button state with an unresolved dropped pin.
card = (root / 'WrapPin/Features/Map/LocationSelectionCard.swift').read_text()
fakes += r'''
@MainActor struct Selection {
    let model: AppModel
    let location: LocationTarget?
    let isResolvingAddress = true
    let isPaired = true
    let usesBuiltInTunnel = false
    let tunnelHandoffApp = (title: "", unused: false)
    var sessionPhase: DeviceSessionPhase { model.deviceSession.phase }
''' + '\n'.join(extract_member(card, '    private var ' + name + ':') for name in [
    'isActive', 'isShowingActiveTarget', 'canHotRetargetSelectedLocation', 'isWorking',
    'primaryTitle', 'isPrimaryDisabled'
]) + '\n}\n'
probe = (services / 'LocationAccuracyProbe.swift').read_text().split('/// Opt-in')[0]
wire = (services / 'AccessoryGPSConnection.swift').read_text()
progress = wire[wire.index('    enum Progress'):wire.index('    private let channel: Virtual')]
fakes += probe + r'''
enum UIBackgroundTaskIdentifier { case invalid, running }
extension UIApplication {
    func beginBackgroundTask(withName: String, expirationHandler: @escaping () -> Void) -> UIBackgroundTaskIdentifier { .running }
    func endBackgroundTask(_ id: UIBackgroundTaskIdentifier) {}
}
@MainActor final class LocationAccuracyProbe {
    static var denied = false
    static var precise = true
    static var starts = 0
    static var stops = 0
    static var refreshes = 0
    static var extraReads = 0
    static var parisOnRefresh = false
    func startConfirmationRead() {
        Self.extraReads += 1
        if Self.parisOnRefresh {
            Self.latest = LocationDiagnosticSample(latitude: 48.8584, longitude: 2.2945, altitude: 30,
                horizontalAccuracy: 4, timestamp: .now, isSimulatedBySoftware: false, isProducedByAccessory: true)
        }
    }
    func endConfirmationRead() {}
    var isPaused = false
    var hasPreciseLocation: Bool { Self.precise }
    var backgroundActive: Bool { isRunning && Self.precise }
    func refreshNavigation() { Self.refreshes += 1; isPaused = false }
    func beginRestoration() { Self.latest = nil; if Self.restore { Self.read(29, false) } }

    static var restore = true
    static var latest: LocationDiagnosticSample?
    var sample: LocationDiagnosticSample? { Self.latest }
    var isRunning = false
    var authorizationStatus: CLAuthorizationStatus { Self.denied ? .denied : .authorizedAlways }
    var hasLocationAccess: Bool { !Self.denied }
    func stop() { Self.stops += 1; isRunning = false; Self.latest = nil }
    func start(continuously: Bool, navigationAccuracy: Bool = false, initialTimeoutSeconds: Int = 15) {
        Self.latest = nil
        Self.starts += 1
        isRunning = hasLocationAccess
        if isRunning && Self.restore { Self.read(29, false) }
    }
    static func read(_ latitude: Double, _ accessory: Bool) {
        latest = LocationDiagnosticSample(latitude: latitude, longitude: 121, altitude: 1,
            horizontalAccuracy: 4, timestamp: .now, isSimulatedBySoftware: false, isProducedByAccessory: accessory)
    }
}
@MainActor final class AccessoryGPSConnection {
''' + progress + r'''
    static var setupFailure: AccessorySetupError?
    static var connections = 0
    static var delayOne = false
    static var disconnect = false
    static var noSubscription = false
    var previous = 31.0
    static var reportedLatitude = 31.0
    static var freezeSample = false
    static var resubscribe = false
    static var unsubscribe = false
    var reportsPaused = false
    static var staleFrame = false
    static var accelerations = 0
    static var kalmanResets = 0
    func markConfirmed(_ confirmed: Bool) {}
    func accelerateConfirmation(seconds: TimeInterval = 12) { Self.accelerations += 1 }
    func resumeReports() throws {
        reportsPaused = false
        if Self.staleFrame {
            Self.staleFrame = false
            throw AccessoryGPSError.disconnected
        }
    }
    var speedMetresPerSecond = 0.0
    var targetRevision: UInt64 = 0
    var microDriftEnabled = false
    var finished = false
    init(identity: AccessoryGPSIdentity, target: CLLocationCoordinate2D, altitude: Double) throws {
        if let failure = Self.setupFailure { throw failure }
        Self.connections += 1
    }
    func finish() { finished = true }
    func updateTarget(_ c: CLLocationCoordinate2D, revision: UInt64, followsRoute: Bool, resetKalman: Bool = false) {
        targetRevision = revision
        speedMetresPerSecond = followsRoute ? 15 : 0
        if resetKalman { Self.kalmanResets += 1 }
        if Self.delayOne && followsRoute {
            Self.reportedLatitude = previous
            previous = c.latitude
        }
    }
    func run(progress: (Progress) throws -> Void) async throws {
        try progress(.authenticated)
        while Self.noSubscription && !finished {
            try progress(.tick)
            try await Task.sleep(for: .milliseconds(25))
        }
        try progress(.subscribed)
        var subscribed = true
        while !finished {
            if Self.disconnect {
                Self.disconnect = false
                throw AccessoryGPSError.disconnected
            }
            if Self.resubscribe {
                try progress(.unsubscribed)
                try progress(.subscribed)
                Self.resubscribe = false
                subscribed = true
            }
            if Self.unsubscribe {
                try progress(.unsubscribed)
                Self.unsubscribe = false
                subscribed = false
            }
            try progress(.tick)
            if subscribed && !reportsPaused {
                try progress(.locationSent(revision: targetRevision, date: .now))
                if !Self.freezeSample { LocationAccuracyProbe.read(Self.reportedLatitude, true) }
            }
            try await Task.sleep(for: .milliseconds(25))
        }
    }
}
'''
session = (services / 'AccessoryGPSLocationSession.swift').read_text()
sources = fixture['sources'] + session
sources = sources.replace('#if os(iOS) && !targetEnvironment(simulator)', '#if true')
sources = sources.replace('import UIKit', '').replace('@Observable\n', '')
checks = r'''
import CryptoKit
extension AccessoryGPSLocationSession {
    func expireConfirmation() { confirmationDeadline = .now }
    func advanceReportTime(_ seconds: Int) { firstReportTime = ContinuousClock.now - .seconds(seconds) }
    func expireSettings() { settingsDeadline = .now }
    func expireDuration() { stopAt = .now }
    var pausedForSettings: Bool { connection?.reportsPaused == true }
    var sentAfterRefresh: Bool { !refreshingServices && pendingFix?.firstSentAt != nil }
}
extension WalkingSimulationController {
    func startFixture(_ dev: LocalDeviceSessionCoordinator, _ model: AppModel) {
        phase = .preparing
        handleDeviceSessionPhase(dev.phase, deviceSession: dev, appModel: model)
    }
}
@main struct AccessorySessionCheck {
    @MainActor static func wait(seconds: Int = 4, _ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while !condition() && ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        precondition(condition(), "Timed out waiting for state transition")
    }

    @MainActor static func main() async throws {
        let cert = try Data(contentsOf: URL(fileURLWithPath: "test.p7b"))
        let key = try Data(contentsOf: URL(fileURLWithPath: "test.pk8"))
        let identity = try AccessoryGPSIdentity(certificate: cert, privateKey: key)
        let mismatch = P256.Signing.PrivateKey().derRepresentation
        for (c, k) in [(cert, mismatch), (Data([0]), key), (cert.dropLast(), key), (cert + Data([0]), key)] {
            precondition((try? AccessoryGPSIdentity(certificate: c, privateKey: k)) == nil)
        }

        let model = AppModel()
        defer { model.preferences.removeObject(forKey: AppModel.activeSessionRecoveryKey) }
        let dev = model.deviceSession
        let a = LocationTarget(name: "A", subtitle: "", latitude: 31, longitude: 121)
        let b = LocationTarget(name: "B", subtitle: "", latitude: 31.00025, longitude: 121)
        for (major, minor, patch, restricted) in [(26, 6, 2, false), (27, 3, 1, false), (27, 4, 0, true), (27, 4, 1, true), (28, 0, 0, true)] {
            let os = OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: patch)
            precondition(LocationMethod.requiresSystemTransportAccess(on: os) == restricted)
        }
        for stage in [AccessorySetupError.Stage.restricted, .framework, .clientClass, .interface, .client, .connection, .endpoint, .publish] {
            let failure = AccessorySetupError(stage)
            AccessoryGPSConnection.setupFailure = failure
            dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
            let setup = dev.accessorySession!
            precondition(!setup.canQuickRefreshServices && !setup.canRefreshServices)
            setup.beginServicesRefresh()
            precondition(!setup.refreshingServices)
            try await wait { if case .failed = dev.phase { return true }; return false }
            precondition(dev.lastFailureMessage == failure.localizedDescription)
            precondition(dev.accessoryTimeline.last?.name == "accessory_setup_failed")
            precondition(dev.accessoryTimeline.last?.detail == failure.code)
            precondition(setup.sentReports == 0 && !dev.isBusy)
        }
        AccessoryGPSConnection.setupFailure = nil
        print("OS version boundaries and eight setup failures: explicit stage, no location settings prompt, no reports")
        LocationAccuracyProbe.denied = true
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(AccessoryGPSConnection.connections == 0)
        LocationAccuracyProbe.denied = false
        LocationAccuracyProbe.precise = false
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(AccessoryGPSConnection.connections == 0)
        precondition(dev.lastFailureMessage == AccessoryGPSError.preciseLocationRequired.localizedDescription)
        LocationAccuracyProbe.precise = true
        var record = SessionRecoveryRecord.route(from: a, to: b, mode: .driving,
                                                 coordinateMode: .wgs84, speedMetresPerSecond: 30)
        record.locationMethod = .accessoryGPS
        record.customRoutePoints = [a,b].map { SavedRoutePoint(latitude: $0.latitude, longitude: $0.longitude) }
        record.nextCustomRoutePointIndex = 1
        model.activeSessionRecovery = record
        dev.onPhaseChange = { phase in
            if case .active(let target) = phase { model.persistActiveSessionRecovery(at: target) }
        }
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await wait { dev.phase == .active(a) }
        let simulation = WalkingSimulationController()
        let route = try SimulationRoute(coordinates: [a.coordinate,b.coordinate], name: "27.7m")
        simulation.prepare(route: route, destination: b, mode: .driving, coordinateMode: .wgs84)
        simulation.customRouteSpeedKilometresPerHour = 110
        simulation.startFixture(dev, model)
        try await wait { dev.isWaitingForAccessoryLocation && dev.isReconnecting }
        try await Task.sleep(for: .milliseconds(200))
        let saved = try JSONDecoder().decode(SessionRecoveryRecord.self,
            from: model.preferences.data(forKey: AppModel.activeSessionRecoveryKey)!)
        precondition(saved.isRoute && saved.lastReportedLocation == a && saved.customRoutePoints?.count == 2)
        precondition(dev.phase == .active(a) && simulation.phase != .arrived)
        AccessoryGPSConnection.freezeSample = true
        LocationAccuracyProbe.read(b.latitude, true)
        try await Task.sleep(for: .milliseconds(160))
        precondition(dev.isReconnecting && model.activeSessionRecovery?.isRoute == true)
        AccessoryGPSConnection.resubscribe = true
        try await wait { !AccessoryGPSConnection.resubscribe }
        LocationAccuracyProbe.read(b.latitude, true)
        try await Task.sleep(for: .milliseconds(140))
        precondition(dev.isBusy && dev.phase == .active(a), "Do not reuse a sample from the previous subscription")
        AccessoryGPSConnection.reportedLatitude = b.latitude
        AccessoryGPSConnection.freezeSample = false
        try await wait { simulation.phase == .arrived }
        precondition(dev.phase == .active(b) && model.activeSessionRecovery?.kind == .fixedLocation)
        precondition(model.activeSessionRecovery?.locationMethod == .accessoryGPS)
        dev.stop()
        try await wait { dev.phase == .idle }
        precondition(dev.didConfirmLocationClear)

        LocationAccuracyProbe.restore = false
        let verification = Task { await dev.verifyAccessoryRestoration() }
        try await wait { dev.phase == .stopping }
        model.cancelInterruptedSessionRestoration()
        LocationAccuracyProbe.read(29, false)
        await verification.value
        precondition(dev.phase == .idle && !dev.didConfirmLocationClear)
        // Revocation during an active session must not confirm a clear.
        LocationAccuracyProbe.restore = true
        dev.startAccessory(identity: identity, target: b, coordinates: SimulationCoordinates(b))
        try await wait { dev.phase == .active(b) }
        LocationAccuracyProbe.denied = true
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(!dev.didConfirmLocationClear)
        LocationAccuracyProbe.denied = false
        await dev.verifyAccessoryRestoration()
        precondition(dev.didConfirmLocationClear && dev.phase == .idle)
        // Start with no subscription. Refresh the same manager, never tear it down.
        AccessoryGPSConnection.noSubscription = true
        AccessoryGPSConnection.reportedLatitude = a.latitude
        let startCount = LocationAccuracyProbe.starts
        let stopCount = LocationAccuracyProbe.stops
        let beforeRefresh = LocationAccuracyProbe.refreshes
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        precondition(dev.accessorySession?.probe.backgroundActive == true)
        try await wait { LocationAccuracyProbe.refreshes >= beforeRefresh + 2 }
        precondition(dev.isWaitingForAccessoryLocation)
        AccessoryGPSConnection.noSubscription = false
        try await wait { dev.phase == .active(a) }
        let original = dev.accessorySession
        AccessoryGPSConnection.disconnect = true
        try await wait { dev.isReconnecting }
        try await wait { !dev.isReconnecting && dev.phase == .active(a) }
        precondition(original === dev.accessorySession && original?.retryCount == 1)
        precondition(LocationAccuracyProbe.starts == startCount + 1 && LocationAccuracyProbe.stops == stopCount)

        // Reproduce the two 3.5s gaps that used to show interruptions on Build 116.
        AccessoryGPSConnection.freezeSample = true
        let refreshCount = original!.silentRefreshCount
        let initialConnections = AccessoryGPSConnection.connections
        for _ in 1...2 {
            let prior = original?.lastMatchAt
            let sent = original!.sentReports
            try await Task.sleep(for: .milliseconds(3500))
            precondition(original!.sentReports > sent && original!.silentRefreshCount == refreshCount)
            precondition(!dev.isWaitingForAccessoryLocation && !dev.isReconnecting && original!.subscribed)
            LocationAccuracyProbe.read(a.latitude, true)
            try await wait { original?.lastMatchAt != prior }
        }
        original?.probe.isPaused = true
        try await wait { original!.silentRefreshCount == refreshCount + 1 }
        precondition(!dev.isWaitingForAccessoryLocation && !dev.isReconnecting && !original!.guidanceVisible)
        LocationAccuracyProbe.read(a.latitude, false)
        try await wait { original?.consecutiveMisses == 1 }
        try await Task.sleep(for: .milliseconds(100))
        precondition(original?.consecutiveMisses == 1 && !dev.isReconnecting)
        LocationAccuracyProbe.read(a.latitude, true)
        try await wait { original?.consecutiveMisses == 0 }
        precondition(AccessoryGPSConnection.connections == initialConnections)
        print("Build 116 repro: two gaps, pause, isolated internal fix, no banner or reconnect")
        AccessoryGPSConnection.freezeSample = false
        // Persistent drift (>25m): recover silently first, then pause for verification.
        let previousRefreshes = original!.silentRefreshCount
        AccessoryGPSConnection.reportedLatitude = 31.00050
        try await Task.sleep(for: .milliseconds(180))
        precondition(!dev.isReconnecting && !dev.isWaitingForAccessoryLocation)
        try await wait { original!.silentRefreshCount > previousRefreshes }
        precondition(!dev.isWaitingForAccessoryLocation && !dev.isReconnecting && (original?.targetError ?? 0) > 50)
        try await wait(seconds: 6) { dev.isReconnecting }
        precondition(!original!.guidanceVisible && original!.subscribed)
        AccessoryGPSConnection.reportedLatitude = a.latitude
        try await wait { !dev.isReconnecting && !dev.isWaitingForAccessoryLocation }
        precondition(original?.retryCount == 1)
        AccessoryGPSConnection.disconnect = true
        try await wait { original?.retryAt != nil }
        precondition(original!.retryAt!.timeIntervalSinceNow > 65 && !original!.subscribed)
        precondition(AccessoryGPSConnection.connections == initialConnections)
        dev.stop()
        try await wait { dev.phase == .idle }
        precondition(LocationAccuracyProbe.starts == startCount + 1 && LocationAccuracyProbe.stops == stopCount + 1)

        // A delayed route must save the matched point, never the pending head.
        let end = LocationTarget(name: "End", subtitle: "", latitude: 31.005, longitude: 121)
        record.destination = end
        record.customRoutePoints = [a,end].map { SavedRoutePoint(latitude: $0.latitude, longitude: $0.longitude) }
        model.activeSessionRecovery = record
        model.lastRecoverySaveDate = nil
        AccessoryGPSConnection.delayOne = true
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await wait { dev.phase == .active(a) }
        let drive = WalkingSimulationController()
        let longRoute = try SimulationRoute(coordinates: [a.coordinate,end.coordinate], name: "Lag")
        drive.prepare(route: longRoute, destination: end, mode: .driving, coordinateMode: .wgs84)
        drive.customRouteSpeedKilometresPerHour = 54
        drive.startFixture(dev, model)
        try await Task.sleep(for: .milliseconds(8450))
        let recovered = try JSONDecoder().decode(SessionRecoveryRecord.self,
            from: model.preferences.data(forKey: AppModel.activeSessionRecoveryKey)!)
        guard case .active(let matched) = dev.phase else { fatalError("No confirmed location") }
        precondition(recovered.isRoute && recovered.lastReportedLocation.latitude > a.latitude)
        precondition(matched.latitude == AccessoryGPSConnection.reportedLatitude)
        precondition(matched.latitude < drive.currentCoordinate!.latitude && !dev.isReconnecting)
        precondition(dev.activeSimulationCoordinates?.latitude == matched.latitude)
        print("Delayed route in metres", drive.distanceTravelled, "confirmed", (matched.latitude - 31) * 110880,
              "saved", (recovered.lastReportedLocation.latitude - 31) * 110880)

        // The source keeps producing fresh timestamps at the last coordinate.
        AccessoryGPSConnection.delayOne = false
        try await wait(seconds: 8) { dev.isWaitingForAccessoryLocation && dev.isReconnecting }
        precondition(dev.accessorySession?.guidanceVisible == false)
        let held = drive.distanceTravelled
        try await Task.sleep(for: .milliseconds(1250))
        precondition(held == drive.distanceTravelled && dev.phase == .active(matched))
        AccessoryGPSConnection.reportedLatitude = drive.currentCoordinate!.latitude
        try await wait { !dev.isReconnecting }
        drive.stop(using: dev)
        try await wait { dev.phase == .idle }

        AccessoryGPSConnection.reportedLatitude = a.latitude
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await wait { dev.phase == .active(a) }
        LocationAccuracyProbe.precise = false
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(!dev.didConfirmLocationClear)
        // No subscription at all: both soft refreshes must precede the one
        // allowed startup retry, and the second timeout must stop the worker.
        LocationAccuracyProbe.precise = true
        AccessoryGPSConnection.noSubscription = true
        let attempts = AccessoryGPSConnection.connections
        let refreshes = LocationAccuracyProbe.refreshes
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await Task.sleep(for: .seconds(6))
        precondition(AccessoryGPSConnection.connections == attempts + 1)
        precondition(LocationAccuracyProbe.refreshes == refreshes + 3)
        try await wait { AccessoryGPSConnection.connections == attempts + 2 }
        try await Task.sleep(for: .seconds(7))
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(AccessoryGPSConnection.connections == attempts + 2)
        precondition(dev.lastFailureMessage == AccessoryGPSError.noSubscription.localizedDescription)
        precondition(dev.accessorySession == nil && !dev.isBusy)
        AccessoryGPSConnection.noSubscription = false
        AccessoryGPSConnection.freezeSample = true
        LocationAccuracyProbe.restore = true
        LocationAccuracyProbe.parisOnRefresh = true
        let paris = LocationTarget(name: "Paris", subtitle: "", latitude: 48.8584, longitude: 2.2945)
        let reads = LocationAccuracyProbe.extraReads
        dev.startAccessory(identity: identity, target: paris, coordinates: SimulationCoordinates(paris))
        dev.accessorySession?.durationMinutes = 15
        precondition(dev.accessorySession?.scheduledEnd == nil)
        try await wait { dev.phase == .active(paris) }
        let expectedStop = dev.accessorySession?.scheduledEnd
        precondition(expectedStop != nil)
        precondition(LocationAccuracyProbe.extraReads > reads)
        LocationAccuracyProbe.parisOnRefresh = false
        let originalParis = dev.accessorySession
        let countBefore = AccessoryGPSConnection.connections
        let accelerations = AccessoryGPSConnection.accelerations
        let switchReads = LocationAccuracyProbe.extraReads
        precondition(dev.retargetAccessory(to: a, coordinates: SimulationCoordinates(a)))
        try await wait { (originalParis?.sentReports ?? 0) > 0 }
        precondition(LocationAccuracyProbe.extraReads == switchReads + 1)
        LocationAccuracyProbe.latest = LocationDiagnosticSample(latitude: 48.8584, longitude: 2.2945,
            altitude: 30, horizontalAccuracy: 4, timestamp: .now,
            isSimulatedBySoftware: false, isProducedByAccessory: true)
        try await wait { originalParis?.confirmationIssue == .offTarget }
        LocationAccuracyProbe.read(a.latitude, true)
        try await wait { dev.phase == .active(a) }
        precondition(originalParis === dev.accessorySession && AccessoryGPSConnection.connections == countBefore)
        precondition(AccessoryGPSConnection.accelerations == accelerations + 1)
        LocationAccuracyProbe.parisOnRefresh = true
        precondition(dev.retargetAccessory(to: paris, coordinates: SimulationCoordinates(paris)))
        try await wait { dev.phase == .active(paris) }
        precondition(LocationAccuracyProbe.extraReads == switchReads + 2)
        precondition(originalParis === dev.accessorySession && AccessoryGPSConnection.connections == countBefore)
        precondition(AccessoryGPSConnection.accelerations == accelerations + 2)
        // Hot-retarget while still verifying an unconfirmed target (Paris -> A -> B).
        LocationAccuracyProbe.parisOnRefresh = false
        precondition(dev.retargetAccessory(to: a, coordinates: SimulationCoordinates(a)))
        precondition(dev.phase == .connecting && dev.canRetargetAccessory)
        precondition(dev.retargetAccessory(to: b, coordinates: SimulationCoordinates(b)))
        try await wait { (originalParis?.sentReports ?? 0) > 0 }
        LocationAccuracyProbe.read(b.latitude, true)
        try await wait { dev.phase == .active(b) }
        precondition(originalParis === dev.accessorySession && AccessoryGPSConnection.connections == countBefore)
        print("Paris round trip + rapid hot-retarget: same channel, rejected prior point, immediate fresh reads passed")
        precondition(originalParis?.scheduledEnd == expectedStop)
        originalParis?.expireDuration()
        try await wait { dev.phase == .idle }
        precondition(dev.didConfirmLocationClear)
        LocationAccuracyProbe.parisOnRefresh = false
        // Reproduce the Paris readback. Cover a lost subscription, a dropped
        // channel, and iOS suspending us across both authorization callbacks.
        for mode in ["unsubscribe", "disconnect", "suspended", "inflight", "cancel", "expire"] {
            dev.startAccessory(identity: identity, target: paris, coordinates: SimulationCoordinates(paris))
            try await wait { (dev.accessorySession?.sentReports ?? 0) > 0 }
            let session = dev.accessorySession!
            LocationAccuracyProbe.read(31, false)
            try await wait { session.confirmationIssue == .notAccessory }
            precondition(!session.canRefreshServices && !session.guidanceVisible)
            precondition(!session.canQuickRefreshServices && session.friendlyDiagnosis == nil)
            let beforeReads = LocationAccuracyProbe.extraReads
            session.advanceReportTime(2)
            try await wait { LocationAccuracyProbe.extraReads == beforeReads + 1 }
            session.advanceReportTime(5)
            try await wait { LocationAccuracyProbe.extraReads == beforeReads + 2 }
            precondition(!session.guidanceVisible)
            session.advanceReportTime(8)
            try await wait { session.canRefreshServices }
            session.beginServicesRefresh()
            AccessoryGPSConnection.staleFrame = mode == "inflight"
            precondition(session.refreshingServices)
            session.expireConfirmation()
            if mode == "cancel" {
                dev.stop()
                try await wait { dev.phase == .idle }
                precondition(!session.refreshingServices)
                continue
            }
            if mode != "suspended" {
                LocationAccuracyProbe.denied = true
                try await wait { session.pausedForSettings }
                let reports = session.sentReports
                if mode == "disconnect" {
                    AccessoryGPSConnection.disconnect = true
                    try await wait { dev.isReconnecting }
                } else if mode == "unsubscribe" {
                    AccessoryGPSConnection.unsubscribe = true
                    try await wait { !AccessoryGPSConnection.unsubscribe }
                } else if mode == "expire" {
                    session.expireSettings()
                    try await wait { if case .failed = dev.phase { return true }; return false }
                    precondition(!dev.didConfirmLocationClear && session.retryCount == 0)
                    LocationAccuracyProbe.denied = false
                    continue
                }
                try await Task.sleep(for: .milliseconds(250))
                precondition(session.sentReports == reports && session.retryCount == 0)
                LocationAccuracyProbe.denied = false
            }
            // An old matching fix from before the first post-refresh send is insufficient.
            LocationAccuracyProbe.latest = LocationDiagnosticSample(latitude: 48.8584, longitude: 2.2945,
                altitude: 30, horizontalAccuracy: 4, timestamp: .now,
                isSimulatedBySoftware: false, isProducedByAccessory: true)
            session.becameActive()
            if mode == "unsubscribe" { AccessoryGPSConnection.resubscribe = true }
            try await wait { session.sentAfterRefresh }
            try await Task.sleep(for: .milliseconds(100))
            precondition(session.waitingForLocation && dev.phase != .active(paris))
            LocationAccuracyProbe.latest = LocationDiagnosticSample(latitude: 48.8584, longitude: 2.2945,
                altitude: 30, horizontalAccuracy: 4, timestamp: .now,
                isSimulatedBySoftware: false, isProducedByAccessory: true)
            try await wait { dev.phase == .active(paris) }
            precondition(session === dev.accessorySession && session.retryCount == 0)
            dev.stop()
            try await wait { dev.phase == .idle }
            precondition(dev.didConfirmLocationClear)
        }
        print("Paris Settings recovery: subscription, disconnect, suspension, stale fix, cancel, timeout passed")
        // At the warning threshold keep the connection. Manual retry requires a new send.
        dev.startAccessory(identity: identity, target: paris, coordinates: SimulationCoordinates(paris))
        try await wait { (dev.accessorySession?.sentReports ?? 0) > 0 }
        let keptSession = dev.accessorySession!
        LocationAccuracyProbe.read(31, false)
        try await wait { keptSession.confirmationIssue == .notAccessory }
        keptSession.advanceReportTime(8)
        try await wait { keptSession.guidanceVisible && keptSession.canRefreshServices }
        precondition(dev.accessorySession === keptSession && keptSession.retryCount == 0)
        keptSession.retryVerificationNow()
        precondition(!keptSession.guidanceVisible && !keptSession.canQuickRefreshServices)
        precondition(!keptSession.sentAfterRefresh && keptSession.confirmationSamples == 0)
        LocationAccuracyProbe.latest = LocationDiagnosticSample(latitude: 48.8584, longitude: 2.2945,
            altitude: 30, horizontalAccuracy: 4, timestamp: .now,
            isSimulatedBySoftware: false, isProducedByAccessory: true)
        try await wait { keptSession.sentAfterRefresh }
        try await Task.sleep(for: .milliseconds(100))
        precondition(dev.phase == .connecting)
        LocationAccuracyProbe.latest = LocationDiagnosticSample(latitude: 48.8584, longitude: 2.2945,
            altitude: 30, horizontalAccuracy: 4, timestamp: .now,
            isSimulatedBySoftware: false, isProducedByAccessory: true)
        try await wait { dev.phase == .active(paris) }
        precondition(dev.accessorySession === keptSession && keptSession.retryCount == 0)
        // A failed jump must not renew the deadline or spend the reconnect budget.
        let beforeTimeout = AccessoryGPSConnection.connections
        let preview = Selection(model: model, location: a)
        precondition(preview.primaryTitle == "Update Location" && !preview.isPrimaryDisabled)
        precondition(dev.phase == .active(paris) && !keptSession.waitingForLocation)
        precondition(dev.retargetAccessory(to: a, coordinates: SimulationCoordinates(a)))
        precondition(preview.primaryTitle == "Verifying location" && preview.isPrimaryDisabled)
        let next = Selection(model: model, location: b)
        precondition(next.primaryTitle == "Update Location" && !next.isPrimaryDisabled)
        try await wait { keptSession.sentAfterRefresh }
        LocationAccuracyProbe.read(b.latitude, true)
        try await wait { keptSession.confirmationIssue == .offTarget }
        keptSession.expireConfirmation()
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(dev.didConfirmLocationClear && !dev.isBusy && dev.accessorySession == nil)
        precondition(preview.primaryTitle == "Try Again" && !preview.isPrimaryDisabled)
        precondition(dev.lastFailureMessage?.contains(AccessoryGPSError.noFix.localizedDescription) == true)
        precondition(dev.accessoryReadbackReport?.contains("issue=offTarget") == true)
        precondition(dev.accessoryTimeline.contains { $0.name == "confirmation_timeout" })
        precondition(keptSession.retryCount == 0 && AccessoryGPSConnection.connections == beforeTimeout)
        // A fresh start can fail to confirm too, then Try Again must be usable.
        dev.startAccessory(identity: identity, target: paris, coordinates: SimulationCoordinates(paris))
        try await wait { dev.accessorySession?.sentAfterRefresh == true }
        dev.accessorySession?.expireConfirmation()
        try await wait { if case .failed = dev.phase { return true }; return false }
        precondition(dev.didConfirmLocationClear && !dev.isBusy && dev.lastAccessoryRetries == 0)
        precondition(dev.accessoryReadbackReport?.contains("issue=noUpdate") == true)
        dev.startAccessory(identity: identity, target: a, coordinates: SimulationCoordinates(a))
        try await wait { dev.accessorySession?.sentAfterRefresh == true }
        LocationAccuracyProbe.read(a.latitude, true)
        try await wait { dev.phase == .active(a) }
        dev.stop()
        try await wait { dev.phase == .idle }
        precondition(dev.didConfirmLocationClear)
        precondition(AccessoryGPSConnection.kalmanResets > 0)
        print("Paris: delayed prompt, manual retry, bounded startup/retarget, verified restoration and restart passed")
        print("Accessory GPS: permission, subscription timeout, reconnect, drift, delayed route, freeze, arrival and restoration passed")
    }
}
'''
with tempfile.TemporaryDirectory(prefix='wrappin-gps-') as directory:
    tmp = Path(directory)
    def run(*command):
        subprocess.run(command, cwd=tmp, check=True, timeout=150)
    # Ephemeral, unrelated self-signed test identity. Never reads the app Keychain.
    run('openssl', 'req', '-new', '-newkey', 'ec', '-pkeyopt', 'ec_paramgen_curve:prime256v1',
        '-x509', '-nodes', '-subj', '/CN=Local Unit Test', '-keyout', 'test.pem', '-out', 'test.crt', '-days', '1')
    run('openssl', 'crl2pkcs7', '-nocrl', '-certfile', 'test.crt', '-outform', 'DER', '-out', 'test.p7b')
    run('openssl', 'pkcs8', '-topk8', '-nocrypt', '-in', 'test.pem', '-outform', 'DER', '-out', 'test.pk8')
    (tmp / 'main.swift').write_text(fakes + sources + checks)
    run('xcrun', 'swiftc', '-parse-as-library', '-module-cache-path', str(tmp / 'cache'), 'main.swift',
        str(services / 'AccessoryGPSProtocol.swift'), '-o', 'check')
    run('./check')

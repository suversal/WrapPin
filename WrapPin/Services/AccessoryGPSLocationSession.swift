#if os(iOS) && !targetEnvironment(simulator)
import CoreLocation
import Foundation
import Observation
import UIKit

@MainActor
@Observable
final class AccessoryGPSLocationSession {
    struct Outcome {
        let restored: Bool
        let mayHaveAppliedLocation: Bool
        let error: Error?
    }

    private let identity: AccessoryGPSIdentity
    private var coordinates: SimulationCoordinates
    let probe = LocationAccuracyProbe()
#if os(iOS)
    func haltMovement() { connection?.haltMovement() }

    var terrainElevation: Double? {
        didSet { connection?.terrainElevation = terrainElevation }
    }

    var microDriftEnabled = false {
        didSet { connection?.microDriftEnabled = microDriftEnabled }
    }
#endif
    private var connection: AccessoryGPSConnection?
    private var stopped = false
    private(set) var subscribed = false
    private(set) var guidanceVisible = false
    private(set) var retryAt: Date?
    private var firstReportTime: ContinuousClock.Instant?
    private var confirmationRefreshes = 0
    private(set) var silentRefreshCount = 0
    var consecutiveMisses: Int { watchdog?.misses ?? 0 }
    var trackingStatus: String {
        if retryAt != nil { return String(localized: "Waiting to reconnect") }
        if !subscribed { return String(localized: "Waiting for a location request") }
        if waitingForLocation { return status }
        if (watchdog?.otherSourceCount ?? 0) >= 2 { return String(localized: "Checking location source") }
        if consecutiveMisses > 0 { return String(localized: "Checking location accuracy") }
        if watchdog?.isRefreshing == true { return String(localized: "Checking for new location data") }
        return status
    }
    private var sentLocation = false
    private var pendingFix: AccessoryGPSFixRequest?
    private var confirmationDeadline: ContinuousClock.Instant?
    // A fixed point change or a reconnect must not extend the user's limit.
    private var durationStarted = false
    private var stopAt: ContinuousClock.Instant?
    private(set) var scheduledEnd: Date?
    var durationMinutes = 0
    private var watchdog: AccessoryGPSTrackingWatchdog?
    private var deadReckoning = AccessoryGPSDeadReckoningDetector()
    private let sessionStartedAt = ContinuousClock.now
    private(set) var timeline: [AccessoryGPSEvent] = []
    private var targetRevision: UInt64 = 0
    private var retryBudget = AccessoryGPSRetryBudget()
    private struct RoutePoint {
        var fix: AccessoryGPSFixRequest
        let confirm: () -> Void
    }
    // Only confirmed points may update the published location and recovery file.
    // Keep delayed observations attached to their own progress callback.
    private var routePoints: [RoutePoint] = []
    private var pendingProgress: (() -> Void)?
    private var lastConfirmedLocation: CLLocation?
    private var lastSentTarget: CLLocation?
    private var lastObservation: Date?
    private var lastObservedSample: LocationDiagnosticSample?
    private var subscriptionStarted: ContinuousClock.Instant?
    private var refreshCount = 0
    private var settingsDeadline: ContinuousClock.Instant?
    private(set) var servicesOffAt: ContinuousClock.Instant?
    private var sawServicesOff: Bool { servicesOffAt != nil }
    private var returnedFromSettings = false
    var refreshingServices: Bool { settingsDeadline != nil }
    var canRetarget: Bool { !stopped && subscribed && !refreshingServices && retryAt == nil }
    var canQuickRefreshServices: Bool {
        !stopped && !refreshingServices && probe.hasLocationAccess && probe.hasPreciseLocation
            && confirmationIssue != .software && confirmationIssue != .awaitingSecondFix
    }
    var canRefreshServices: Bool {
        guidanceVisible && !stopped && pendingFix?.firstSentAt != nil && !refreshingServices &&
        confirmationIssue != .software && confirmationIssue != .awaitingSecondFix
    }

    var stageHeadline: String {
        if refreshingServices {
            if servicesOffAt != nil {
                return String(localized: "Location Services turned off — switch back on soon")
            }
            return String(localized: "Waiting for Location Services refresh")
        }
        if retryAt != nil {
            return String(localized: "Reconnecting Accessory GPS")
        }
        if !subscribed {
            return String(localized: "Waiting for iOS to request accessory GPS")
        }
        if pendingFix != nil {
            if pendingFix?.firstSentAt == nil {
                return String(localized: "Sending target location to iOS…")
            }
            return String(localized: "Sent target — waiting for iOS to switch")
        }
        return String(localized: "Accessory GPS active")
    }

    var friendlyDiagnosis: String? {
        if refreshingServices {
            if servicesOffAt != nil {
                return String(localized: "Detected Location Services OFF. Wait a few seconds, turn it back ON, then return to WrapPin.")
            }
            return String(localized: "Target is held for 90 seconds. Turn Location Services OFF for a few seconds and back ON in Settings, then return.")
        }
        if !subscribed {
            return String(localized: "iOS has not subscribed to the virtual accessory yet. If this stalls, tap Refresh Location Services to wake up iOS.")
        }
        if deadReckoning.isFrozen {
            return String(localized: "iOS locationd appears stuck on the previous position. Refresh Location Services to clear the system cache.")
        }
        let distanceText = targetError.map(Self.formattedDistance)
        switch confirmationIssue {
        case .notAccessory:
            if let distanceText {
                return String(format: NSLocalizedString("Target sent, but iOS is still returning your real location (%@ away). Refresh Location Services to switch.", comment: ""), distanceText)
            }
            return String(localized: "Target sent, but iOS is still returning your real location. Refresh Location Services to switch.")
        case .offTarget:
            if let distanceText {
                return String(format: NSLocalizedString("Target sent, but iOS is still holding the previous position (%@ away). Refresh Location Services to clear the cache.", comment: ""), distanceText)
            }
            return String(localized: "Target sent, but iOS is still holding the previous position. Refresh Location Services to clear the cache.")
        case .noUpdate, .oldUpdate:
            return String(localized: "Target sent, but iOS has not reported a new location yet. Wait a moment or tap Refresh Location Services.")
        case .uncertainty:
            return String(localized: "Accessory signal received, but horizontal accuracy is still >50 m. Waiting for it to settle.")
        case .software:
            return String(localized: "iOS is reporting a software-simulated location. Stop any other simulation method first.")
        case .sourceUnknown:
            return String(localized: "iOS did not report the location source yet. Continuing to verify…")
        case .awaitingSecondFix:
            return String(localized: "Near destination — waiting for a second confirmation reading.")
        case nil:
            return nil
        }
    }

    private static func formattedDistance(_ metres: Double) -> String {
        if metres >= 1000 {
            let km = metres / 1000
            if km >= 100 {
                return String(format: NSLocalizedString("%.0f km", comment: ""), km)
            }
            return String(format: NSLocalizedString("%.1f km", comment: ""), km)
        }
        return String(format: NSLocalizedString("%.0f m", comment: ""), metres)
    }
    private(set) var confirmationIssue: AccessoryFixIssue?
    private(set) var confirmationSamples = 0
    private(set) var sentReports = 0
    private(set) var linkAcknowledged = false
    private(set) var lastTimeoutIssue: AccessoryFixIssue?
    private(set) var lastTimeoutSamples = 0
    private var backgroundExpired = false
    private(set) var status = String(localized: "Waiting for Accessory GPS")
    private(set) var lastMatchAt: Date?
    private(set) var targetError: Double?
    private(set) var lastRecoveryReason: String?
    var retryCount: Int { retryBudget.attempts }
    var readbackReport: String {
        let reason = lastTimeoutIssue ?? confirmationIssue
        let samples = lastTimeoutIssue == nil ? confirmationSamples : lastTimeoutSamples
        return "sent=\(sentReports) linkAck=\(linkAcknowledged) samples=\(samples) issue=\(reason?.rawValue ?? "none") subscribed=\(subscribed) misses=\(consecutiveMisses) refreshes=\(silentRefreshCount)"
    }
    private var confirmingArrival: Bool { pendingFix?.isArrival == true }
    private var backgroundTask = UIBackgroundTaskIdentifier.invalid
    private(set) var waitingForLocation = false

    init(identity: AccessoryGPSIdentity, coordinates: SimulationCoordinates) {
        self.identity = identity
        self.coordinates = coordinates
    }

    private var target: CLLocation {
        CLLocation(latitude: coordinates.latitude, longitude: coordinates.longitude)
    }

    func updateRoute(_ coordinates: SimulationCoordinates, arriving: Bool, onConfirmed: @escaping () -> Void) {
        let previous = lastSentTarget ?? target
        self.coordinates = coordinates
        if arriving {
            pendingProgress = onConfirmed
            requestConfirmation(previousTarget: previous, timeout: .seconds(10), isArrival: true)
        } else {
            targetRevision &+= 1
            // A point replaced before the wire sent it must never be matched.
            routePoints.removeAll { $0.fix.firstSentAt == nil }
            routePoints.append(RoutePoint(fix: AccessoryGPSFixRequest(
                target: target, previousTarget: previous, revision: targetRevision
            ), confirm: onConfirmed))
            if routePoints.count > 8 { routePoints.removeFirst() }
        }
        connection?.updateTarget(coordinate, revision: targetRevision, followsRoute: !arriving)
    }

    func retarget(_ coordinates: SimulationCoordinates) {
        let wasConfirmed = pendingFix == nil || lastConfirmedLocation != nil
        let previous = pendingFix == nil ? target : (lastConfirmedLocation ?? target)
        self.coordinates = coordinates
        routePoints.removeAll()
        pendingProgress = nil
        lastTimeoutIssue = nil
        sentReports = 0
        beginBackgroundTask()
        deadReckoning.reset()
        recordEvent("retarget", detail: "rev=\(targetRevision &+ 1) kalman=\(wasConfirmed)")
        requestConfirmation(previousTarget: previous, timeout: .seconds(20))
        status = String(localized: "Verifying new location")
        connection?.updateTarget(coordinate, revision: targetRevision, followsRoute: false, resetKalman: wasConfirmed)
        connection?.accelerateConfirmation(seconds: 12)
        probe.refreshNavigation()
    }

    func prepare() {
        guard !stopped else { return }
        beginBackgroundTask()
        probe.start(continuously: true, navigationAccuracy: true)
    }

    func becameActive() {
        guard !stopped else { return }
        if refreshingServices { returnedFromSettings = true }
        probe.refreshNavigation()
    }

    func beginServicesRefresh() {
        guard (canRefreshServices || canQuickRefreshServices), probe.hasLocationAccess, probe.hasPreciseLocation else { return }
        recordEvent("services_refresh_start")
        beginBackgroundTask()
        settingsDeadline = ContinuousClock.now + .seconds(90)
        servicesOffAt = nil
        returnedFromSettings = false
        waitingForLocation = true
        guidanceVisible = true
        watchdog = nil
        probe.endConfirmationRead()
        firstReportTime = nil
    }

    func retryVerificationNow() {
        guard !stopped, subscribed, !refreshingServices else { return }
        silentRefreshCount += 1
        deadReckoning.reset()
        recordEvent("manual_retry", detail: "rev=\(targetRevision)")
        confirmationDeadline = ContinuousClock.now + .seconds(15)
        connection?.updateTarget(coordinate, revision: targetRevision, followsRoute: false, resetKalman: true)
        connection?.accelerateConfirmation(seconds: 12)
        probe.refreshNavigation()
        probe.startConfirmationRead()
    }

    // Only an explicit trip to Settings can suspend the normal startup limits.
    // iOS can suspend the process between OFF and ON, so a foreground return
    // also starts a fresh verification even if neither callback was delivered.
    private func holdForSettings() throws -> Bool {
        guard let deadline = settingsDeadline else { return false }
        guard ContinuousClock.now < deadline else {
            settingsDeadline = nil
            try checkAccess()
            throw AccessoryGPSError.noFix
        }
        if probe.authorizationStatus == .denied {
            if servicesOffAt == nil { servicesOffAt = .now }
            connection?.reportsPaused = true
            return true
        }
        try checkAccess()
        guard sawServicesOff || returnedFromSettings else { return true }
        // The last frame can still be in flight if the app was suspended.
        // Keep the refresh window until the wire is clean. A stale frame
        // triggers one new connection through the settings recovery path.
        try connection?.resumeReports()
        connection?.accelerateConfirmation()
        settingsDeadline = nil
        lastTimeoutIssue = nil
        lastObservation = nil
        lastObservedSample = nil
        refreshCount = 0
        subscriptionStarted = subscribed ? nil : .now
        requestConfirmation(previousTarget: pendingFix?.previousTarget, timeout: .seconds(20),
                            isArrival: confirmingArrival)
        deadReckoning.reset()
        recordEvent("services_refresh_resume", detail: "rev=\(targetRevision)")
        probe.refreshNavigation()
        connection?.updateTarget(coordinate, revision: targetRevision, followsRoute: false)
        return false
    }

    private func checkAccess() throws {
        guard probe.hasLocationAccess else { throw AccessoryGPSError.locationPermission }
        guard probe.hasPreciseLocation else { throw AccessoryGPSError.preciseLocationRequired }
    }

    func stop() {
        stopped = true
        connection?.finish()
    }

    func run(onActive: () -> Void, onRecovering: () -> Void, onRestoring: () -> Void) async -> Outcome {
        defer {
            endBackgroundTask()
            settingsDeadline = nil
            retryAt = nil
            waitingForLocation = false
            connection = nil
            probe.stop()
        }
        waitingForLocation = true
        let authorizationDeadline = ContinuousClock.now + .seconds(45)
        while probe.authorizationStatus == .notDetermined, !stopped, !Task.isCancelled,
              ContinuousClock.now < authorizationDeadline {
            try? await Task.sleep(for: .milliseconds(200))
        }
        guard !stopped, !Task.isCancelled else {
            return Outcome(restored: false, mayHaveAppliedLocation: false, error: nil)
        }
        do { try checkAccess() } catch {
            return Outcome(restored: false, mayHaveAppliedLocation: false, error: error)
        }
        // Do not wait 5 s for an internal GPS fix before iAP2 auth — waking
        // internal GNSS early poisons locationd's fusion cache (Reloc pattern).
        guard !stopped else { return Outcome(restored: false, mayHaveAppliedLocation: false, error: nil) }

        beginBackgroundTask()
        recordEvent("session_start")
        requestConfirmation(timeout: .seconds(20))
        let altitude = 10.0
        var failure: Error?
        while !stopped {
            subscribed = false
            do {
                try checkAccess()
                subscriptionStarted = nil
                let wire = try AccessoryGPSConnection(identity: identity, target: coordinate, altitude: altitude)
                linkAcknowledged = false
                wire.targetRevision = targetRevision
                connection = wire
#if os(iOS)
                wire.terrainElevation = terrainElevation
                wire.microDriftEnabled = microDriftEnabled
#endif
                try await wire.run { progress in
                    switch progress {
                    case .authenticated:
                        guard !stopped else { break }
                        try checkAccess()
                        recordEvent("iap2_authenticated")
                        waitingForLocation = true
                        subscriptionStarted = .now
                        refreshCount = 0
                        status = String(localized: "Waiting for a location request")
                        probe.refreshNavigation()
                    case .subscribed:
                        subscribed = true
                        subscriptionStarted = nil
                        recordEvent("location_subscribed")
                        if pendingFix != nil { status = confirmationStatus }
                    case .locationAcknowledged:
                        linkAcknowledged = true
                        recordEvent("location_link_ack")
                    case .unsubscribed:
                        subscribed = false
                        connection?.markConfirmed(false)
                        deadReckoning.reset()
                        recordEvent("location_unsubscribed")
                        if refreshingServices { break }
                        retryBudget.interrupted(at: .now)
                        guard !stopped else { break }
                        if subscriptionStarted == nil {
                            subscriptionStarted = .now
                            refreshCount = 0
                        }
                        lastRecoveryReason = String(localized: "Location subscription interrupted")
                        if pendingFix != nil {
                            // Samples and sends from different subscriptions cannot form a pair.
                            // Keep the existing deadline so subscription churn stays bounded.
                            pendingFix?.firstMatchingSample = nil
                            pendingFix?.firstSentAt = nil
                            confirmationIssue = nil
                            confirmationSamples = 0
                            probe.endConfirmationRead()
                            firstReportTime = nil
                            confirmationRefreshes = 0
                        } else {
                            requestConfirmation(timeout: .seconds(20))
                            connection?.updateTarget(coordinate, revision: targetRevision, followsRoute: false)
                            onRecovering()
                        }
                        status = String(localized: "Waiting for a location request")
                    case .locationSent(let revision, let date):
                        sentLocation = true
                        guard revision == targetRevision else { break }
                        sentReports += 1
                        lastSentTarget = target
                        if let i = routePoints.indices.last, routePoints[i].fix.revision == revision,
                           routePoints[i].fix.firstSentAt == nil {
                            routePoints[i].fix.firstSentAt = date
                        }
                        if pendingFix?.revision == revision, pendingFix?.firstSentAt == nil {
                            pendingFix?.firstSentAt = date
                            firstReportTime = .now
                            recordEvent("first_nmea_sent", detail: "rev=\(revision)")
                            // Request the new point only after its own revision went out.
                            if pendingFix?.previousTarget != nil, !confirmingArrival {
                                probe.startConfirmationRead()
                            }
                        }
                    case .tick:
                        try checkLocation(onActive: onActive, onRecovering: onRecovering)
                    }
                }
                break
            } catch {
                connection = nil
                subscribed = false
                probe.endConfirmationRead()
                guard !stopped else { break }
                // A switch can tear down the transport as well as the subscription.
                // Wait without sending or spending the automatic retry budget.
                if refreshingServices, Self.isRecoverable(error) {
                    subscribed = false
                    onRecovering()
                    do {
                        while !stopped && !Task.isCancelled {
                            if try !holdForSettings() { break }
                            try await Task.sleep(for: .milliseconds(200))
                        }
                    } catch {
                        if !stopped { failure = error }
                        break
                    }
                    guard !stopped, !Task.isCancelled else { break }
                    continue
                }
                guard Self.isRecoverable(error), let delay = retryBudget.retryDelay(at: .now) else {
                    failure = error
                    break
                }
                lastRecoveryReason = error.localizedDescription
                waitingForLocation = true
                firstReportTime = nil
                pendingFix?.firstSentAt = nil
                confirmationIssue = nil
                guidanceVisible = delay > .seconds(2)
                status = String(localized: "Reconnecting Accessory GPS")
                beginBackgroundTask()
                onRecovering()
                do { try await waitForRetry(delay) }
                catch { if !stopped { failure = error }; break }
                guard !stopped, !Task.isCancelled else { break }
                retryBudget.didRetry(at: .now)
                requestConfirmation(previousTarget: pendingFix?.previousTarget, timeout: .seconds(15),
                                    isArrival: pendingFix?.isArrival == true)
            }
        }
        connection = nil
        waitingForLocation = false
        if sentLocation {
            beginBackgroundTask()
            status = String(localized: "Checking real location")
            onRestoring()
            let restored = await Self.confirmRestored(using: probe, while: { !self.backgroundExpired })
            return Outcome(restored: restored, mayHaveAppliedLocation: true, error: failure)
        }
        return Outcome(restored: false, mayHaveAppliedLocation: false, error: failure)
    }

    private func waitForRetry(_ delay: Duration) async throws {
        let deadline = ContinuousClock.now + delay
        if delay > .seconds(2) {
            retryAt = Date().addingTimeInterval(Double(delay.components.seconds))
        }
        defer { retryAt = nil }
        while !stopped, ContinuousClock.now < deadline {
            try Task.checkCancellation()
            if refreshingServices {
                retryAt = nil
                while !stopped && !Task.isCancelled {
                    if try !holdForSettings() { return }
                    try await Task.sleep(for: .milliseconds(200))
                }
                return
            }
            try checkAccess()
            if let stopAt, ContinuousClock.now >= stopAt { stop(); break }
            try await Task.sleep(until: min(deadline, ContinuousClock.now + .milliseconds(250)), clock: .continuous)
        }
    }

    private var coordinate: CLLocationCoordinate2D {
        CLLocationCoordinate2D(latitude: coordinates.latitude, longitude: coordinates.longitude)
    }

    private var confirmationStatus: String {
        confirmingArrival ? String(localized: "Confirming destination") : String(localized: "Waiting for Accessory GPS")
    }

    // Match the closest eligible sent revision. A tie selects the earlier point
    // on loops. Consuming the prefix prevents a late sample from rewinding progress.
    private func matchRoute(_ location: CLLocation) -> Bool {
        let now = Date()
        var best: (index: Int, distance: Double)?
        for (index, point) in routePoints.enumerated() {
            let fix = point.fix
            guard let sent = fix.firstSentAt, now.timeIntervalSince(sent) <= 6,
                  fix.confirms(location, producedByAccessory: true, now: now) else { continue }
            let distance = location.distance(from: fix.target)
            if distance < (best?.distance ?? .infinity) { best = (index, distance) }
        }
        guard let best else { return false }
        let point = routePoints[best.index]
        routePoints.removeFirst(best.index + 1)
        point.confirm()
        return true
    }

    private func checkLocation(onActive: () -> Void, onRecovering: () -> Void) throws {
        guard !stopped else { return }
        if let stopAt, ContinuousClock.now >= stopAt {
            stop()
            return
        }
        if try holdForSettings() { return }
        try checkAccess()
        let now = ContinuousClock.now
        if !subscribed, let start = subscriptionStarted {
            let elapsed = now - start
            if elapsed >= .seconds(8) { throw AccessoryGPSError.noSubscription }
            if refreshCount < 2, elapsed >= .seconds(refreshCount == 0 ? 2 : 5) {
                refreshCount += 1
                probe.refreshNavigation()
            }
        }
        var observation: LocationDiagnosticSample?
        if subscribed, let sample = probe.sample, isNewObservation(sample) {
            lastObservation = sample.timestamp
            lastObservedSample = sample
            targetError = sample.location.distance(from: target)
            observation = sample
        }
        if pendingFix != nil, let confirmationDeadline {
            if subscribed, let firstReportTime {
                let elapsed = now - firstReportTime
                if confirmationRefreshes < 2, elapsed >= .seconds(confirmationRefreshes == 0 ? 2 : 5) {
                    confirmationRefreshes += 1
                    silentRefreshCount += 1
                    probe.refreshNavigation()
                    probe.startConfirmationRead()
                    if confirmationRefreshes == 1 { connection?.accelerateConfirmation() }
                    if confirmationIssue == nil { confirmationIssue = .noUpdate }
                }
                if !guidanceVisible, elapsed >= .seconds(8) { guidanceVisible = true }
            }
            let checkedAt = Date()
            let frozenByDeadReckoning: Bool
            if let sample = observation {
                frozenByDeadReckoning = deadReckoning.observe(
                    coordinate: CLLocationCoordinate2D(latitude: sample.latitude, longitude: sample.longitude),
                    verticalAccuracy: sample.verticalAccuracy,
                    isProducedByAccessory: sample.isProducedByAccessory == true && sample.isSimulatedBySoftware != true,
                    moving: !routePoints.isEmpty
                )
            } else {
                frozenByDeadReckoning = false
            }
            if frozenByDeadReckoning {
                lastRecoveryReason = String(localized: "iOS locationd dead-reckoning detected")
                guidanceVisible = true
                recordEvent("dead_reckoning_detected")
            }
            if let sample = observation, pendingFix?.firstSentAt != nil {
                confirmationSamples += 1
                confirmationIssue = frozenByDeadReckoning
                    ? .offTarget
                    : pendingFix?.rejection(for: sample.location,
                        accessory: sample.isProducedByAccessory, software: sample.isSimulatedBySoftware, now: checkedAt)
                if confirmationIssue == nil && confirmingArrival { confirmationIssue = .awaitingSecondFix }
            }
            if let sample = observation, !frozenByDeadReckoning,
               pendingFix?.accept(sample.location, producedByAccessory: sample.isProducedByAccessory == true &&
                                  sample.isSimulatedBySoftware != true, now: checkedAt) == true {
                probe.endConfirmationRead()
                connection?.markConfirmed(true)
                confirmationIssue = nil
                lastTimeoutIssue = nil
                lastConfirmedLocation = sample.location
                lastMatchAt = sample.timestamp
                recordEvent("location_confirmed", detail: String(format: "err=%.1fm", targetError ?? 0))
                self.pendingFix = nil
                self.confirmationDeadline = nil
                firstReportTime = nil
                guidanceVisible = false
                watchdog = AccessoryGPSTrackingWatchdog(at: now)
                watchdog?.observe(sample.timestamp, matched: true, external: true, at: now)
                retryBudget.confirmed(at: now)
                waitingForLocation = false
                status = String(localized: "Location confirmed")
                if !durationStarted {
                    durationStarted = true
                    if [15, 30, 60, 120].contains(durationMinutes) {
                        stopAt = now + .seconds(durationMinutes * 60)
                        scheduledEnd = Date().addingTimeInterval(Double(durationMinutes * 60))
                    }
                }
                endBackgroundTask()
                let progress = pendingProgress
                pendingProgress = nil
                progress?()
                onActive()
            } else if now >= confirmationDeadline {
                guard pendingFix?.firstSentAt != nil else { throw AccessoryGPSError.noSubscription }
                // Reloc pattern: never tear down a healthy, subscribed iAP2 channel
                // just because locationd/CLNMEAScreener is slow to accept a jump.
                // Keep streaming DGPS NMEA, surface the 1-tap refresh banner, and
                // nudge CoreLocation periodically until locationd adopts the point.
                guidanceVisible = true
                if confirmationIssue == nil { confirmationIssue = .noUpdate }
                self.confirmationDeadline = now + .seconds(12)
                silentRefreshCount += 1
                connection?.accelerateConfirmation(seconds: 12)
                probe.refreshNavigation()
                probe.startConfirmationRead()
            }
            return
        }
        guard watchdog != nil, subscribed else { return }
        if let sample = observation, (-1...10).contains(Date().timeIntervalSince(sample.timestamp)) {
            let external = sample.isProducedByAccessory == true && sample.isSimulatedBySoftware != true
            let location = sample.location
            let frozen = deadReckoning.observe(
                coordinate: location.coordinate,
                verticalAccuracy: sample.verticalAccuracy,
                isProducedByAccessory: external,
                moving: !routePoints.isEmpty || (connection?.speedMetresPerSecond ?? 0) > 0
            )
            let matched = external && !frozen && (routePoints.isEmpty
                ? AccessoryGPSFixRequest.holdsPosition(location, near: target)
                : matchRoute(location))
            let refreshing = watchdog?.isRefreshing == true
            watchdog?.observe(sample.timestamp, matched: matched, external: external && !frozen, at: now)
            if frozen {
                lastRecoveryReason = String(localized: "iOS locationd dead-reckoning detected")
                recordEvent("dead_reckoning_detected")
            }
            if matched {
                if refreshing { probe.endConfirmationRead() }
                lastMatchAt = sample.timestamp
                lastConfirmedLocation = location
                status = routePoints.isEmpty ? String(localized: "Location confirmed")
                    : String(localized: "Following delayed location updates")
            }
        }
        let speed = connection?.speedMetresPerSecond ?? 0
        let motion = AccessoryGPSTrackingWatchdog.Motion(moving: !routePoints.isEmpty || speed > 0, speed: speed)
        switch watchdog?.action(at: now, motion: motion, paused: probe.isPaused) {
        case .refresh:
            watchdog?.refreshed(at: now)
            // Keep the authenticated channel and the background request alive.
            // A transient pause does not stop a route or open a Home banner.
            silentRefreshCount += 1
            if probe.isPaused || lastObservation == lastMatchAt {
                lastRecoveryReason = String(localized: "Checking for new location data")
            } else if !routePoints.isEmpty {
                lastRecoveryReason = String(localized: "Route progress unconfirmed")
            } else {
                lastRecoveryReason = String(localized: "Location differs from the target")
            }
            probe.refreshNavigation()
            probe.startConfirmationRead()
            connection?.accelerateConfirmation()
        case .verify:
            retryBudget.interrupted(at: now)
            connection?.markConfirmed(false)
            requestConfirmation(timeout: .seconds(20))
            connection?.updateTarget(coordinate, revision: targetRevision, followsRoute: false, resetKalman: true)
            onRecovering()
        default: break
        }
    }

    private func recordEvent(_ name: String, detail: String = "") {
        let elapsed = sessionStartedAt.duration(to: .now)
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        timeline.append(AccessoryGPSEvent(elapsedSeconds: max(0, seconds), name: name, detail: detail))
        if timeline.count > 80 { timeline.removeFirst(timeline.count - 80) }
    }

    private static func isRecoverable(_ error: Error) -> Bool {
        switch error as? AccessoryGPSError {
        case .disconnected?, .timeout?, .noSubscription?, .noFix?: true
        default: false
        }
    }

    private func isNewObservation(_ sample: LocationDiagnosticSample) -> Bool {
        guard let last = lastObservedSample else {
            return sample.timestamp > (lastObservation ?? .distantPast)
        }
        if sample.timestamp > last.timestamp { return true }
        guard sample.timestamp == last.timestamp else { return false }
        return abs(sample.latitude - last.latitude) >= 1e-7
            || abs(sample.longitude - last.longitude) >= 1e-7
            || sample.isProducedByAccessory != last.isProducedByAccessory
            || sample.isSimulatedBySoftware != last.isSimulatedBySoftware
    }

    private func beginBackgroundTask() {
        guard backgroundTask == .invalid else { return }
        backgroundExpired = false
        backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "WrapPin Accessory GPS") { [weak self] in
            self?.backgroundExpired = true
            self?.endBackgroundTask()
        }
    }

    private func endBackgroundTask() {
        guard backgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundTask)
        backgroundTask = .invalid
    }

    private func requestConfirmation(previousTarget: CLLocation? = nil, timeout: Duration, isArrival: Bool = false) {
        waitingForLocation = true
        targetRevision &+= 1
        probe.endConfirmationRead()
        confirmationSamples = 0
        confirmationIssue = nil
        targetError = nil
        firstReportTime = nil
        confirmationRefreshes = 0
        guidanceVisible = false
        if !isArrival, let latest = routePoints.last { pendingProgress = latest.confirm }
        pendingFix = AccessoryGPSFixRequest(
            target: CLLocation(latitude: coordinates.latitude, longitude: coordinates.longitude),
            previousTarget: previousTarget ?? routePoints.last?.fix.previousTarget, revision: targetRevision,
            isArrival: isArrival, previousReport: lastConfirmedLocation
        )
        status = confirmationStatus
        routePoints.removeAll()
        confirmationDeadline = ContinuousClock.now + timeout
        watchdog = nil
    }

    static func confirmRestored(using existingProbe: LocationAccuracyProbe? = nil,
                                while keepWaiting: () -> Bool = { true }) async -> Bool {
        let probe = existingProbe ?? LocationAccuracyProbe()
        let stoppedAt = Date()
        if existingProbe != nil {
            guard probe.hasLocationAccess, probe.hasPreciseLocation else { return false }
            probe.beginRestoration()
        } else {
            probe.start(continuously: true, initialTimeoutSeconds: 20)
        }
        defer { if existingProbe == nil { probe.stop() } }
        return await probe.waitForSample(seconds: 20, while: {
            keepWaiting() && (probe.authorizationStatus == .notDetermined ||
                (probe.hasLocationAccess && probe.hasPreciseLocation))
        }, matching: {
            AccessoryGPSFixRequest.confirmsRestoration(
                $0.location, after: stoppedAt, producedByAccessory: $0.isProducedByAccessory,
                simulatedBySoftware: $0.isSimulatedBySoftware
            )
        }) != nil
    }
}

private extension LocationDiagnosticSample {
    var location: CLLocation {
        CLLocation(coordinate: CLLocationCoordinate2D(latitude: latitude, longitude: longitude),
                   altitude: altitude, horizontalAccuracy: horizontalAccuracy, verticalAccuracy: -1,
                   timestamp: timestamp)
    }
}

private extension LocationAccuracyProbe {
    func waitForSample(seconds: TimeInterval, while keepWaiting: () -> Bool = { true },
                       matching predicate: (LocationDiagnosticSample) -> Bool) async -> LocationDiagnosticSample? {
        let deadline = ContinuousClock.now + .seconds(seconds)
        while ContinuousClock.now < deadline, keepWaiting(), !Task.isCancelled {
            if let sample, predicate(sample) { return sample }
            if !isRunning { break }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return nil
    }
}
#endif

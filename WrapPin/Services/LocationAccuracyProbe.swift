import CoreLocation
import Foundation
import Observation

struct LocationDiagnosticSample: Sendable {
    let latitude: Double
    let longitude: Double
    let altitude: Double
    let horizontalAccuracy: Double
    let verticalAccuracy: Double
    let timestamp: Date
    let isSimulatedBySoftware: Bool?
    let isProducedByAccessory: Bool?

    init(
        latitude: Double,
        longitude: Double,
        altitude: Double,
        horizontalAccuracy: Double,
        verticalAccuracy: Double = -1,
        timestamp: Date,
        isSimulatedBySoftware: Bool?,
        isProducedByAccessory: Bool?
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.altitude = altitude
        self.horizontalAccuracy = horizontalAccuracy
        self.verticalAccuracy = verticalAccuracy
        self.timestamp = timestamp
        self.isSimulatedBySoftware = isSimulatedBySoftware
        self.isProducedByAccessory = isProducedByAccessory
    }
}

/// Opt-in probe. Samples stay in memory and are cleared when Connection Health
/// closes; nothing is persisted or sent to analytics.
@MainActor
@Observable
final class LocationAccuracyProbe: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var isRunning = false
    private(set) var sample: LocationDiagnosticSample?
    private(set) var message: String?

    private let manager = CLLocationManager()
    private var confirmationManager: CLLocationManager?

    // Starting an already active CLLocationManager does not request another
    // initial fix. Keep navigation alive while a new reader requests one.
    func startConfirmationRead() {
        guard isRunning, usesNavigationAccuracy, updatesStarted,
              hasLocationAccess, hasPreciseLocation else { return }
        endConfirmationRead()
        let reader = CLLocationManager()
        reader.desiredAccuracy = kCLLocationAccuracyBest
        reader.distanceFilter = kCLDistanceFilterNone
        confirmationManager = reader
        reader.delegate = self
        reader.startUpdatingLocation()
    }

    func endConfirmationRead() {
        confirmationManager?.delegate = nil
        confirmationManager?.stopUpdatingLocation()
        confirmationManager = nil
    }
    var authorizationStatus: CLAuthorizationStatus { manager.authorizationStatus }

    var hasLocationAccess: Bool {
        authorizationStatus == .authorizedAlways || authorizationStatus == .authorizedWhenInUse
    }

    var authorizationTitle: String {
        switch authorizationStatus {
        case .notDetermined: String(localized: "Not requested")
        case .authorizedWhenInUse: String(localized: "While Using the App")
        case .authorizedAlways: String(localized: "Always")
        case .denied: String(localized: "Denied")
        case .restricted: String(localized: "Restricted")
        @unknown default: String(localized: "Unknown")
        }
    }

    var hasPreciseLocation: Bool { manager.accuracyAuthorization == .fullAccuracy }
    var backgroundActive: Bool { updatesStarted && navigationActivity != nil }
    private(set) var isPaused = false

    // Keep the same manager and activity across authentication, reconnects
    // and restoration. Never momentarily release the only background request.
    // Perform Reloc's non-destructive accuracy-tier nudge (Best -> 150ms ->
    // BestForNavigation) so locationd re-evaluates the external MFi provider.
    func refreshNavigation() {
        guard isRunning, usesNavigationAccuracy, hasLocationAccess, hasPreciseLocation else { return }
        if updatesStarted {
            manager.desiredAccuracy = kCLLocationAccuracyBest
            manager.startUpdatingLocation()
            nudgeTask?.cancel()
            nudgeTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(150))
                guard !Task.isCancelled, let self, self.isRunning, self.usesNavigationAccuracy,
                      self.updatesStarted, self.hasLocationAccess, self.hasPreciseLocation else { return }
                self.manager.desiredAccuracy = kCLLocationAccuracyBestForNavigation
                self.manager.startUpdatingLocation()
            }
        } else {
            beginUpdates()
        }
        isPaused = false
    }

    func beginRestoration() {
        sample = nil
        startedAt = Date()
        refreshNavigation()
        startConfirmationRead()
    }

    func locationManagerDidPauseLocationUpdates(_ manager: CLLocationManager) {
        guard manager === self.manager, isRunning, usesNavigationAccuracy else { return }
        isPaused = true
        sample = nil
    }

    private var startedAt: Date?
    private var updatesStarted = false
    private var capturesContinuously = false
    private var usesNavigationAccuracy = false
    private var initialTimeoutSeconds = 15
    private var timeoutTask: Task<Void, Never>?
    private var nudgeTask: Task<Void, Never>?
    private var navigationActivity: CLBackgroundActivitySession?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start(continuously: Bool = false, navigationAccuracy: Bool = false, initialTimeoutSeconds: Int = 15) {
        stop()
        capturesContinuously = continuously
        usesNavigationAccuracy = navigationAccuracy
        self.initialTimeoutSeconds = initialTimeoutSeconds
        manager.activityType = navigationAccuracy ? .otherNavigation : .other
        manager.desiredAccuracy = navigationAccuracy ? kCLLocationAccuracyBestForNavigation : kCLLocationAccuracyBest
        isRunning = true
        startedAt = Date()

        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways, .authorizedWhenInUse:
            beginUpdates()
        case .denied where usesNavigationAccuracy:
            break
        case .denied, .restricted:
            finish(with: "WrapPin 没有定位权限，请检查系统设置。")
        @unknown default:
            finish(with: "定位权限状态无法识别。")
        }
    }

    func stop() {
        finish(with: nil)
        startedAt = nil
        capturesContinuously = false
        usesNavigationAccuracy = false
        sample = nil
    }

    private func beginUpdates() {
        guard isRunning, !updatesStarted else { return }
        guard !usesNavigationAccuracy || hasPreciseLocation else { return }
        updatesStarted = true
        isPaused = false
        if usesNavigationAccuracy {
            manager.allowsBackgroundLocationUpdates = true
            navigationActivity = CLBackgroundActivitySession()
        }
        manager.startUpdatingLocation()
        // The accessory session owns its confirmation deadline across Settings.
        guard !usesNavigationAccuracy else { return }
        let timeout = initialTimeoutSeconds
        timeoutTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: .seconds(timeout))
            } catch {
                return
            }
            guard let self, self.isRunning else { return }
            self.finish(with: "\(timeout) 秒内没有收到新的定位回调。")
        }
    }

    private func finish(with message: String?) {
        suspendUpdates()
        isRunning = false
        self.message = message
    }

    private func suspendUpdates() {
        endConfirmationRead()
        manager.stopUpdatingLocation()
        navigationActivity?.invalidate()
        navigationActivity = nil
        manager.allowsBackgroundLocationUpdates = false
        timeoutTask?.cancel()
        timeoutTask = nil
        nudgeTask?.cancel()
        nudgeTask = nil
        updatesStarted = false
        isPaused = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager, isRunning else { return }
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            beginUpdates()
        case .denied where usesNavigationAccuracy:
            suspendUpdates()
            sample = nil
        case .denied, .restricted:
            finish(with: "WrapPin 没有定位权限，请检查系统设置。")
        case .notDetermined:
            break
        @unknown default:
            finish(with: "定位权限状态无法识别。")
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard isRunning, updatesStarted, hasLocationAccess, let startedAt,
              manager === self.manager || manager === confirmationManager else { return }
        guard let location = locations.last(where: {
            $0.horizontalAccuracy >= 0 && $0.timestamp >= startedAt.addingTimeInterval(-1)
        }) else { return }

        if let sample {
            if location.timestamp < sample.timestamp { return }
            if location.timestamp == sample.timestamp,
               abs(location.coordinate.latitude - sample.latitude) < 1e-7,
               abs(location.coordinate.longitude - sample.longitude) < 1e-7,
               location.sourceInformation?.isProducedByAccessory == sample.isProducedByAccessory,
               location.sourceInformation?.isSimulatedBySoftware == sample.isSimulatedBySoftware {
                return
            }
        }
        isPaused = false
        sample = LocationDiagnosticSample(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            altitude: location.altitude,
            horizontalAccuracy: location.horizontalAccuracy,
            verticalAccuracy: location.verticalAccuracy,
            timestamp: location.timestamp,
            isSimulatedBySoftware: location.sourceInformation?.isSimulatedBySoftware,
            isProducedByAccessory: location.sourceInformation?.isProducedByAccessory
        )
        if capturesContinuously {
            timeoutTask?.cancel()
            timeoutTask = nil
        } else {
            finish(with: nil)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        guard isRunning, manager === self.manager else { return }
        if usesNavigationAccuracy, (error as? CLError)?.code == .denied {
            suspendUpdates()
            sample = nil
            return
        }
        if (error as? CLError)?.code == .locationUnknown {
            return // Keep waiting until the bounded timeout.
        }
        if usesNavigationAccuracy {
            isPaused = true
            sample = nil
            return
        }
        finish(with: "定位读取失败，请检查 WrapPin 的定位权限。")
    }
}

#!/usr/bin/env python3
"""Run the production probe against an offline location manager and background activity."""
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / 'WrapPin/Services/LocationAccuracyProbe.swift').read_text()
source = source.replace('import Observation', '').replace('@Observable', '').replace('@preconcurrency ', '')
source = source.replace('CLLocationManager', 'TestManager').replace('CLBackgroundActivitySession', 'TestActivity')
fakes = r'''
import Foundation
import CoreLocation

// macOS marks the iOS When In Use case unavailable.
enum CLAuthorizationStatus {
    case notDetermined, denied, restricted, authorizedAlways, authorizedWhenInUse
}
protocol TestManagerDelegate: AnyObject {}
@MainActor final class TestManager {
    weak var delegate: (any TestManagerDelegate)?
    var authorizationStatus = CLAuthorizationStatus.notDetermined
    var accuracyAuthorization = CLAccuracyAuthorization.fullAccuracy
    var desiredAccuracy = 0.0
    var activityType = CLActivityType.other
    var distanceFilter = 0.0
    var pausesLocationUpdatesAutomatically = true
    var allowsBackgroundLocationUpdates = false
    var starts = 0
    var stops = 0
    var permissionRequests = 0
    func requestWhenInUseAuthorization() { permissionRequests += 1 }
    func startUpdatingLocation() { starts += 1 }
    func stopUpdatingLocation() { stops += 1 }
}

@MainActor final class TestActivity {
    static var created = 0
    static var ended = 0
    init() { Self.created += 1 }
    func invalidate() { Self.ended += 1 }
}
'''
checks = r'''
extension LocationAccuracyProbe {
    static func verify() {
        let probe = LocationAccuracyProbe()
        let manager = probe.manager
        probe.start(continuously: true, navigationAccuracy: true)
        precondition(manager.permissionRequests == 1 && manager.starts == 0)
        manager.authorizationStatus = .authorizedWhenInUse
        manager.accuracyAuthorization = .reducedAccuracy
        probe.locationManagerDidChangeAuthorization(manager)
        precondition(!probe.hasPreciseLocation && !probe.backgroundActive && manager.starts == 0)
        manager.accuracyAuthorization = .fullAccuracy
        probe.locationManagerDidChangeAuthorization(manager)
        precondition(probe.backgroundActive && manager.allowsBackgroundLocationUpdates)
        precondition(!manager.pausesLocationUpdatesAutomatically && TestActivity.created == 1)
        let stops = manager.stops
        let sample = CLLocation(latitude: 31, longitude: 121)
        probe.locationManager(manager, didUpdateLocations: [sample])
        precondition(probe.sample != nil)
        probe.locationManagerDidPauseLocationUpdates(manager)
        precondition(probe.isPaused && probe.sample == nil && probe.backgroundActive)
        probe.refreshNavigation()
        probe.refreshNavigation()
        precondition(manager.starts == 3 && manager.stops == stops && !probe.isPaused)
        probe.locationManager(manager, didUpdateLocations: [sample])
        probe.startConfirmationRead()
        let first = probe.confirmationManager!
        precondition(first !== manager && first.starts == 1 && manager.stops == stops)
        precondition(probe.backgroundActive && TestActivity.created == 1)
        probe.startConfirmationRead()
        precondition(first.stops == 1 && first.delegate == nil)
        let fresh = probe.confirmationManager!
        let paris = CLLocation(coordinate: .init(latitude: 48.8584, longitude: 2.2945),
            altitude: 0, horizontalAccuracy: 4, verticalAccuracy: -1,
            timestamp: sample.timestamp.addingTimeInterval(0.1))
        probe.locationManager(first, didUpdateLocations: [paris])
        precondition(probe.sample?.latitude == 31)
        probe.locationManager(fresh, didUpdateLocations: [paris])
        precondition(probe.sample?.latitude == 48.8584)
        // Same-timestamp coordinate jump must not be dropped.
        let london = CLLocation(coordinate: .init(latitude: 51.5074, longitude: -0.1278),
            altitude: 0, horizontalAccuracy: 4, verticalAccuracy: -1,
            timestamp: paris.timestamp)
        probe.locationManager(fresh, didUpdateLocations: [london])
        precondition(probe.sample?.latitude == 51.5074)
        probe.endConfirmationRead()
        precondition(fresh.stops == 1 && probe.backgroundActive)
        probe.beginRestoration()
        let restoration = probe.confirmationManager!
        precondition(probe.sample == nil && probe.backgroundActive && manager.stops == stops)
        precondition(TestActivity.created == 1 && TestActivity.ended == 0)
        manager.authorizationStatus = .denied
        probe.locationManagerDidChangeAuthorization(manager)
        precondition(!probe.backgroundActive && !manager.allowsBackgroundLocationUpdates)
        precondition(restoration.stops == 1 && probe.confirmationManager == nil)
        probe.locationManager(manager, didUpdateLocations: [paris])
        precondition(probe.sample == nil)
        manager.authorizationStatus = .authorizedWhenInUse
        probe.locationManagerDidChangeAuthorization(manager)
        precondition(probe.backgroundActive && TestActivity.created == 2)
        probe.locationManager(manager, didUpdateLocations: [paris])
        precondition(probe.sample?.latitude == 48.8584)
        probe.stop()
        manager.authorizationStatus = .authorizedAlways
        probe.locationManagerDidChangeAuthorization(manager)
        probe.refreshNavigation()
        precondition(TestActivity.ended == 2 && TestActivity.created == 2 && !probe.isRunning)

        // A diagnostic one-shot must not acquire an accessory background activity.
        probe.start()
        probe.locationManager(manager, didUpdateLocations: [CLLocation(latitude: 31, longitude: 121)])
        precondition(probe.sample != nil && !probe.isRunning && TestActivity.created == 2)
        print("Accessory GPS probe: permission, precision, pause, reconnect, verification and release passed")
    }
}
@main struct ProbeChecks {
    @MainActor static func main() { LocationAccuracyProbe.verify() }
}
'''
with tempfile.TemporaryDirectory(prefix='wrappin-probe-') as directory:
    tmp = Path(directory)
    swift = tmp / 'probe.swift'
    swift.write_text(fakes + source + checks)
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-module-cache-path', str(tmp / 'cache'),
                    str(swift), '-o', str(tmp / 'probe')], check=True)
    subprocess.run([str(tmp / 'probe')], check=True, timeout=15)

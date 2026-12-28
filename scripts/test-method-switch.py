"""Compile the production handoff against a delayed device and a missing pairing record."""
import subprocess
import tempfile
from pathlib import Path

root = Path(__file__).resolve().parents[1]
app = (root / 'WrapPin/App/AppModel.swift').read_text()
method = app[app.index('    private(set) var isSwitchingMethod'):app.index('    func setLocationMethod(')]
swift = r'''
import Foundation
enum LocationMethod: String { case developer, accessoryGPS }
enum Phase: Equatable { case active(Int), idle, stopping, failed(String) }
struct Record { var startedAt = Date(); var isRoute = true; var destination: Int? = 99 }
@MainActor final class Session {
    var phase = Phase.active(42)
    var isBusy = false
    var didConfirmLocationClear = false
    var stops = 0
    func stop() { stops += 1; phase = .stopping }
}
@MainActor final class Route {
    enum Mode { case walking, paused, preparing, failed }
    var phase = Mode.walking
    func prepareForSwitch() { phase = .preparing }
    func handleDeviceSessionPhase(_ state: Phase, deviceSession: Session, appModel: Model) {
        if case .active = state { phase = .walking } else { phase = .failed }
    }
}
@MainActor final class Model {
    static let locationMethodKey = "test"
    struct Preferences { func set(_ value: String, forKey: String) {} }
    let preferences = Preferences()
    var locationMethod = LocationMethod.developer
    var activeSessionRecovery: Record? = Record()
    var interruptedSession: Record?
    var routeController: Route? = Route()
    var isRunningRouteSession: Bool { activeSessionRecovery?.isRoute == true }
    let deviceSession = Session()
    var isResettingPairing = false, isStartingLocationSession = false, isRestoringInterruptedSession = false
    var ready = true
    var pairingService: Model { self }
    var record: Data? = Data()
    func pairingRecordData() async throws -> Data? { record }
    var starts = 0
    func isReady(for method: LocationMethod) -> Bool { ready }
    func startLocationSession(at: Int, selectedTarget: Int, historyTarget: Int, recovery: Record, switching: Bool) async {
        precondition(deviceSession.didConfirmLocationClear && deviceSession.phase == .idle)
        precondition(at == 42 && selectedTarget == (recovery.destination ?? 42) && switching)
        starts += 1
        deviceSession.phase = .active(at)
    }
''' + method + r'''
    func cancel() { switchCancelled = true }
}
@main struct Tests {
    @MainActor static func main() async {
        for scenario in 0...7 {
            let model = Model()
            if scenario == 2 { model.locationMethod = .accessoryGPS; model.record = nil }
            if scenario == 5 { model.ready = false }
            if scenario == 6 { model.locationMethod = .accessoryGPS; model.activeSessionRecovery = Record(isRoute:false,destination:nil); model.routeController = nil }
            let task = Task { await model.switchActiveMethod() }
            try? await Task.sleep(for: .milliseconds(30))
            let session = model.deviceSession
            if scenario == 2 || scenario == 5 {
                await task.value
                precondition(session.stops == 0 && model.starts == 0)
                continue
            }
            precondition(session.phase == .stopping && model.starts == 0)
            await model.switchActiveMethod()
            precondition(session.stops == 1)
            if scenario == 3 { model.cancel() }
            if scenario == 4 { model.interruptedSession = Record() }
            if scenario == 7 { model.ready = false }
            session.didConfirmLocationClear = scenario != 1
            session.phase = .idle
            await task.value
            precondition(!model.isSwitchingMethod)
            if scenario == 0 || scenario == 6 {
                precondition(model.starts == 1 && model.switchError == nil)
                precondition(model.locationMethod == (scenario == 0 ? .accessoryGPS : .developer))
            } else {
                precondition(model.starts == 0 && model.switchError != nil && model.locationMethod == .developer)
            }
        }
        print("Method switch: confirmed sequential start, both directions, unavailable credentials, cancellation, stale recovery, duplicate and unconfirmed stop passed")
    }
}
'''
with tempfile.TemporaryDirectory() as temp:
    source = Path(temp) / 'Switch.swift'
    executable = Path(temp) / 'check'
    source.write_text(swift)
    subprocess.run(['xcrun', 'swiftc', '-parse-as-library', '-module-cache-path', str(Path(temp)/'cache'),
                    str(source), '-o', str(executable)], check=True)
    subprocess.run([str(executable)], timeout=10, check=True)

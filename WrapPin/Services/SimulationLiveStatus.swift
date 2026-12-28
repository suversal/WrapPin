import ActivityKit
import Foundation
import UIKit

@MainActor
final class SimulationLiveStatus {
    private typealias Session = Activity<SimulationAttributes>
    private var activity: Session?
    private var previous: SimulationAttributes.ContentState?
    private var lastUpdate = Date.distantPast
    private var dismissed = false
    var token: String? { activity?.attributes.token }

    init() {
        for old in Session.activities {
            Task { await old.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func refresh(_ model: AppModel) {
        guard case .active = model.deviceSession.phase,
              model.liveEnabled, ActivityAuthorizationInfo().areActivitiesEnabled else {
            if let current = activity {
                Task { await current.end(nil, dismissalPolicy: .immediate) }
            }
            previous = nil
            activity = nil
            dismissed = false
            return
        }
        let simulation = model.routeController
        let route = model.isRunningRouteSession || simulation?.repeatingAtEndpoint == true
        let state = SimulationAttributes.ContentState(
            accessory: model.locationMethod == .accessoryGPS,
            percent: route ? simulation.map { Int((model.locationMethod == .accessoryGPS ? $0.confirmedProgress : $0.progress) * 100) } : nil,
            paused: route && simulation?.phase == .paused,
            reconnecting: model.deviceSession.isReconnecting)
        let elapsed = Date.now.timeIntervalSince(lastUpdate)
        let content = ActivityContent(state: state, staleDate: Date.now.addingTimeInterval(120))
        if let activity {
            guard activity.activityState != .dismissed, activity.activityState != .ended else {
                dismissed = true
                self.activity = nil
                return
            }
            guard elapsed > 50 || previous?.paused != state.paused ||
                    previous?.reconnecting != state.reconnecting ||
                    (previous?.percent == nil) != (state.percent == nil) ||
                    (previous != state && elapsed >= 5) else { return }
            Task { await activity.update(content) }
        } else {
            guard !dismissed, UIApplication.shared.applicationState == .active else { return }
            activity = try? Session.request(attributes: SimulationAttributes(token: UUID().uuidString),
                                            content: content, pushType: nil)
        }
        previous = state
        lastUpdate = .now
    }
}

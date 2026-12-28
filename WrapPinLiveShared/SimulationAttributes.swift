import ActivityKit
import AppIntents
import Foundation

struct SimulationAttributes: ActivityAttributes {
    let token: String
    struct ContentState: Codable, Hashable {
        var accessory: Bool
        var percent: Int?
        var paused: Bool
        var reconnecting: Bool
    }
}

struct EndSimulationIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Stop & Restore"
    static var isDiscoverable: Bool = false
    @Parameter(title: "Session") var token: String
#if !LIVE_WIDGET
    @Dependency private var model: AppModel
#endif
    init() {}
    init(token: String) { self.token = token }

    @MainActor
    func perform() async throws -> some IntentResult {
#if !LIVE_WIDGET
        if model.liveStatus.token == token, case .active = model.deviceSession.phase {
            model.stopLocationSession()
        }
#endif
        return .result()
    }
}

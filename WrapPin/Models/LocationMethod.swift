import Foundation

enum LocationMethod: String, Codable, CaseIterable {
    case developer
    case accessoryGPS

    var title: String {
        switch self {
        case .developer: String(localized: "Developer Location")
        case .accessoryGPS: String(localized: "Accessory GPS")
        }
    }

    static var supportsAccessoryGPS: Bool {
#if os(iOS) && !targetEnvironment(simulator)
        true
#else
        false
#endif
    }
}

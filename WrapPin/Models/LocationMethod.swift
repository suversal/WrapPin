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

    // The transport used by this app requires a system-only entitlement starting
    // with iOS 27.4. The device check on 24D5036h failed before authentication.
    static func requiresSystemTransportAccess(on version: OperatingSystemVersion) -> Bool {
        (version.majorVersion, version.minorVersion) >= (27, 4)
    }

    static var accessoryRestricted: Bool {
#if os(iOS) && !targetEnvironment(simulator)
        requiresSystemTransportAccess(on: ProcessInfo.processInfo.operatingSystemVersion)
#else
        false
#endif
    }

    static var accessoryRestrictionMessage: String {
        String(localized: "iOS 27.4 and later require a system permission for virtual GPS accessories that this app does not have.")
    }

    static var supportsAccessoryGPS: Bool {
#if os(iOS) && !targetEnvironment(simulator)
        !accessoryRestricted
#else
        false
#endif
    }
}

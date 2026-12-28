import Foundation
import CoreLocation

@main struct ExtrasChecks {
    static func main() throws {
        let start = CLLocationCoordinate2D(latitude: 0, longitude: 179.99999)
        let east = JoystickStep.move(from: start, east: 1, north: 0, distance: 20)!
        precondition(east.longitude < 0 && abs(east.latitude) < 0.000001)
        let north = JoystickStep.move(from: start, east: 0, north: 1, distance: 100)!
        precondition(abs(north.latitude - 0.000899) < 0.00001)
        precondition(JoystickStep.move(from: start, east: 0, north: 0, distance: 5) == nil)
        let profile = try TerrainProfile(data: Data(#"{"elevation":[-5,15,10]}"#.utf8), count: 3)
        precondition(profile.elevation(at: -1) == -5 && profile.elevation(at: 1.1) == 10)
        precondition(profile.elevation(at: 0.25) == 5 && profile.elevation(at: 0.75) == 12.5)
        for invalid in [#"{"elevation":[-9999]}"#, #"{"elevation":[null]}"#, #"{"elevation":[]}"#] {
            precondition((try? TerrainProfile(data: Data(invalid.utf8), count: 1)) == nil)
        }
        for format in LocationRuleFormat.allCases {
            let rules = format.snippet.lowercased()
            precondition(!rules.contains("keyword") && !rules.contains("suffix") && !rules.contains("*"))
            let hosts = rules.split(separator: "\n").filter { $0.contains("reject") }
            precondition(hosts.count == 2 && hosts[0].contains("gs-loc.apple.com"))
            precondition(hosts[1].contains("gs-loc-cn.apple.com"))
        }
        print("Joystick, elevation and exact network rule checks passed")
    }
}

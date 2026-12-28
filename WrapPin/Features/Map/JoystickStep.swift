import CoreLocation
import Foundation

enum JoystickStep {
    static func move(from origin: CLLocationCoordinate2D, east: Double, north: Double,
                     distance: Double) -> CLLocationCoordinate2D? {
        guard CLLocationCoordinate2DIsValid(origin), east.isFinite, north.isFinite,
              distance.isFinite, distance > 0, hypot(east, north) > 0 else { return nil }
        let radians = Double.pi / 180
        let lat = origin.latitude * radians
        let bearing = atan2(east, north)
        let arc = distance / 6_371_008.8
        let value = sin(lat) * cos(arc) + cos(lat) * sin(arc) * cos(bearing)
        let next = asin(max(-1, min(1, value)))
        let offset = atan2(sin(bearing) * sin(arc) * cos(lat), cos(arc) - sin(lat) * sin(next))
        let longitude = (origin.longitude + offset / radians + 540).truncatingRemainder(dividingBy: 360) - 180
        return CLLocationCoordinate2D(latitude: next / radians, longitude: longitude)
    }
}

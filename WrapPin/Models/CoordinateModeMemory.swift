import CoreLocation

// Remembers coordinate-mode choices so users need not switch again for a
// saved place, or for nearby points after switching manually. The newer of
// the place's own choice and a nearby manual choice wins.
struct CoordinateModeMemory: Codable, Equatable, Sendable {
    struct Choice: Codable, Equatable, Sendable {
        let mode: FixedCoordinateMode
        let latitude: Double
        let longitude: Double
        let date: Date
        let isManual: Bool?

        init(mode: FixedCoordinateMode, target: LocationTarget, date: Date, isManual: Bool) {
            self.mode = mode
            self.latitude = target.latitude
            self.longitude = target.longitude
            self.date = date
            self.isManual = isManual
        }
    }

    static let nearbyRadiusMetres: CLLocationDistance = 100_000

    private(set) var placeChoices: [String: Choice] = [:]
    private(set) var lastManualChoice: Choice?

    func mode(for target: LocationTarget) -> FixedCoordinateMode {
        let recommended = FixedCoordinateMode.recommended(for: target)
        let placeChoice = placeChoices[target.id].flatMap { choice in
            let wasLegacyDefault = choice.isManual == nil && choice.mode == Self.legacyDefault(for: target)
            if wasLegacyDefault && choice.mode != recommended { return nil as Choice? }
            if target.coordinatesAreWGS84 == true && choice.isManual != true { return nil }
            return choice
        }
        let nearbyChoice = lastManualChoice.flatMap { choice in
            if choice.latitude == target.latitude, choice.longitude == target.longitude { return choice }
            guard target.coordinatesAreWGS84 != true,
                  Self.distance(from: choice, to: target) <= Self.nearbyRadiusMetres else { return nil as Choice? }
            let origin = LocationTarget(name: "", subtitle: "", latitude: choice.latitude, longitude: choice.longitude)
            return FixedCoordinateMode.recommended(for: origin) == recommended ? choice : nil
        }

        switch (placeChoice, nearbyChoice) {
        case let (place?, nearby?):
            return nearby.date > place.date ? nearby.mode : place.mode
        case let (place?, nil):
            return place.mode
        case let (nil, nearby?):
            return nearby.mode
        case (nil, nil):
            return recommended
        }
    }

    mutating func recordManualChoice(
        _ mode: FixedCoordinateMode,
        for target: LocationTarget,
        at date: Date = .now
    ) {
        let choice = Choice(mode: mode, target: target, date: date, isManual: true)
        placeChoices[target.id] = choice
        lastManualChoice = choice
    }

    // Records the mode a session actually started with for this place.
    mutating func recordUse(
        _ mode: FixedCoordinateMode,
        for target: LocationTarget,
        at date: Date = .now
    ) {
        let isManual = placeChoices[target.id].map { $0.isManual == true && $0.mode == mode } ?? false
        placeChoices[target.id] = Choice(mode: mode, target: target, date: date, isManual: isManual)
    }

    // Keeps per-place choices only for places still saved in favourites or history.
    mutating func retainPlaces(withIDs ids: Set<String>) {
        placeChoices = placeChoices.filter { ids.contains($0.key) }
    }

    mutating func forgetManualChoice() {
        lastManualChoice = nil
    }

    private static func distance(from choice: Choice, to target: LocationTarget) -> CLLocationDistance {
        CLLocation(latitude: choice.latitude, longitude: choice.longitude)
            .distance(from: CLLocation(latitude: target.latitude, longitude: target.longitude))
    }

    private static func legacyDefault(for target: LocationTarget) -> FixedCoordinateMode {
        (18.0...54.0).contains(target.latitude)
            && (73.0...135.0).contains(target.longitude) ? .gcj02 : .wgs84
    }
}

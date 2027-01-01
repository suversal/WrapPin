#if canImport(CoreLocation) && canImport(CryptoKit)
import CoreLocation
import CryptoKit
import Foundation
import Security

struct AccessorySetupError: LocalizedError {
    enum Stage: String {
        case restricted, framework, clientClass, interface, client, connection, endpoint, publish
    }

    let stage: Stage
    let detail: String
    init(_ stage: Stage, _ detail: String = "") {
        self.stage = stage
        self.detail = detail
    }

    var code: String { detail.isEmpty ? stage.rawValue : stage.rawValue + "." + detail }

    var errorDescription: String? {
        let message = switch stage {
        case .restricted: String(localized: "This system requires a private permission to create a virtual GPS accessory.")
        case .framework: String(localized: "The accessory framework could not load.")
        case .clientClass: String(localized: "The accessory client is unavailable.")
        case .interface: String(localized: "The accessory interface is incompatible.")
        case .client: String(localized: "Could not start the accessory client.")
        case .connection: String(localized: "iOS did not create the virtual accessory connection.")
        case .endpoint: String(localized: "Could not create the accessory endpoint.")
        case .publish: String(localized: "iOS did not publish the accessory connection.")
        }
        return "\(message) [\(code)]"
    }
}

enum AccessoryGPSError: LocalizedError {
    case locationPermission, preciseLocationRequired, credentialChangeBusy
    case invalidIdentity, disconnected, protocolError, authentication, timeout, noSubscription, noFix

    var errorDescription: String? {
        switch self {
        case .credentialChangeBusy: String(localized: "Stop the current session before changing GPS credentials.")
        case .preciseLocationRequired: String(localized: "Turn on Precise Location for WrapPin in Settings to verify Accessory GPS.")
        case .locationPermission: String(localized: "Allow location access for WrapPin before using Accessory GPS.")
        case .invalidIdentity: String(localized: "MFi certificate or signing key could not be read.")
        case .disconnected: String(localized: "iOS closed the virtual accessory connection.")
        case .protocolError: String(localized: "The accessory received an unsupported iAP2 response.")
        case .authentication: String(localized: "iOS did not accept the MFi identity.")
        case .timeout: String(localized: "iOS did not confirm the accessory session in time.")
        case .noSubscription: String(localized: "iOS did not request accessory location. Refresh Location Services and try again.")
        case .noFix: String(localized: "Timed out waiting for a matching accessory location.")
        }
    }
}

struct AccessoryGPSIdentity {
    let certificate: Data
    private let signingKey: SecKey

    init(certificate: Data, privateKey: Data) throws {
        guard !certificate.isEmpty, certificate.count <= 64_000, privateKey.count <= 2_048 else {
            throw AccessoryGPSError.invalidIdentity
        }
        guard let key = try? P256.Signing.PrivateKey(derRepresentation: privateKey),
              Self.containsMatchingCertificate(certificate, publicKey: key.publicKey.x963Representation)
        else { throw AccessoryGPSError.invalidIdentity }
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
            kSecAttrKeySizeInBits: 256,
        ]
        guard let signingKey = SecKeyCreateWithData(key.x963Representation as CFData, attributes as CFDictionary, nil) else {
            throw AccessoryGPSError.invalidIdentity
        }
        self.certificate = certificate
        self.signingKey = signingKey
    }

    // Validate the DER PKCS#7 certificate bag and key pair locally. Acceptance
    // of the accessory identity is still determined by the device.
    private static func containsMatchingCertificate(_ data: Data, publicKey: Data) -> Bool {
        guard var content = DERReader(data).sequence(),
              content.take(0x06) == Data([0x2A, 0x86, 0x48, 0x86, 0xF7, 0x0D, 1, 7, 2]),
              let envelope = content.take(0xA0), content.isEmpty,
              var signed = DERReader(envelope).sequence(),
              signed.take(0x02) != nil, signed.take(0x31) != nil,
              signed.take(0x30) != nil, let bag = signed.take(0xA0)
        else { return false }
        _ = signed.take(0xA1) // Optional revocation list.
        guard signed.take(0x31) != nil, signed.isEmpty else { return false }
        var certificates = DERReader(bag)
        var matched = false
        while !certificates.isEmpty {
            guard let der = certificates.take(0x30, includeHeader: true),
                  let cert = SecCertificateCreateWithData(nil, der as CFData)
            else { return false }
            if let key = SecCertificateCopyKey(cert),
               let bytes = SecKeyCopyExternalRepresentation(key, nil),
               bytes as Data == publicKey { matched = true }
        }
        return matched
    }

    func sign(_ digest: Data) throws -> Data {
        guard digest.count == 32,
              let signature = SecKeyCreateSignature(signingKey, .ecdsaSignatureDigestX962SHA256, digest as CFData, nil) else {
            throw AccessoryGPSError.authentication
        }
        return try P256.Signing.ECDSASignature(derRepresentation: signature as Data).rawRepresentation
    }
}

private struct DERReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ data: Data) { bytes = Array(data) }

    var isEmpty: Bool { offset == bytes.count }

    func sequence() -> DERReader? {
        var reader = self
        guard let data = reader.take(0x30), reader.isEmpty else { return nil }
        return DERReader(data)
    }

    mutating func take(_ tag: UInt8, includeHeader: Bool = false) -> Data? {
        let start = offset
        guard offset + 2 <= bytes.count, bytes[offset] == tag else { return nil }
        var size = Int(bytes[offset + 1])
        offset += 2
        if size >= 128 {
            let width = size & 127
            guard (1...2).contains(width), offset + width <= bytes.count else { return nil }
            size = 0
            for _ in 0..<width {
                size = (size << 8) | Int(bytes[offset])
                offset += 1
            }
        }
        guard size <= bytes.count - offset else { return nil }
        defer { offset += size }
        return Data(bytes[(includeHeader ? start : offset)..<(offset + size)])
    }
}

struct IAP2Frame {
    static let sync: UInt8 = 0x80
    static let ack: UInt8 = 0x40
    static let reset: UInt8 = 0x10
    static let maxSize = 4096

    let flags: UInt8
    let sequence: UInt8
    let acknowledgement: UInt8
    let channel: UInt8
    let body: Data

    var encoded: Data {
        var header = Data([0xFF, 0x5A])
        header.append(word(9 + (body.isEmpty ? 0 : body.count + 1)))
        header.append(contentsOf: [flags, sequence, acknowledgement, channel])
        header.append(0 &- header.reduce(0, &+))
        if !body.isEmpty {
            header.append(body)
            header.append(0 &- body.reduce(0, &+))
        }
        return header
    }

    static func consume(_ buffer: inout Data) throws -> IAP2Frame? {
        guard buffer.count >= 9 else { return nil }
        let header = Array(buffer.prefix(9))
        let size = (Int(header[2]) << 8) | Int(header[3])
        guard header[0] == 0xFF, header[1] == 0x5A,
              (9...maxSize).contains(size), size != 10, header.reduce(0, &+) == 0 else {
            throw AccessoryGPSError.protocolError
        }
        guard buffer.count >= size else { return nil }
        let payload = buffer.prefix(size).dropFirst(9)
        guard payload.reduce(0, &+) == 0 else { throw AccessoryGPSError.protocolError }
        buffer.removeFirst(size)
        return IAP2Frame(flags: header[4], sequence: header[5], acknowledgement: header[6],
                         channel: header[7], body: Data(payload.dropLast()))
    }
}

struct IAP2Control {
    let message: Int
    let parameters: [(id: Int, data: Data)]

    var encoded: Data {
        let fields = parameters.reduce(into: Data()) { data, field in
            data.append(word(4 + field.data.count))
            data.append(word(field.id))
            data.append(field.data)
        }
        return Data([0x40, 0x40]) + word(fields.count + 6) + word(message) + fields
    }

    static func consume(_ buffer: inout Data) throws -> IAP2Control? {
        guard buffer.count >= 6 else { return nil }
        let bytes = Array(buffer)
        let size = (Int(bytes[2]) << 8) | Int(bytes[3])
        guard bytes[0] == 0x40, bytes[1] == 0x40, size >= 6 else { throw AccessoryGPSError.protocolError }
        guard bytes.count >= size else { return nil }
        var fields: [(Int, Data)] = []
        var offset = 6
        while offset < size {
            guard size - offset >= 4 else { throw AccessoryGPSError.protocolError }
            let length = (Int(bytes[offset]) << 8) | Int(bytes[offset + 1])
            guard length >= 4, length <= size - offset else { throw AccessoryGPSError.protocolError }
            let id = (Int(bytes[offset + 2]) << 8) | Int(bytes[offset + 3])
            fields.append((id, Data(bytes[(offset + 4)..<(offset + length)])))
            offset += length
        }
        buffer.removeFirst(size)
        return IAP2Control(message: (Int(bytes[4]) << 8) | Int(bytes[5]), parameters: fields)
    }

    static let identification = IAP2Control(message: 0x1D01, parameters: [
        (0, string("WrapPin GPS Probe")), (1, string("GPS Probe")), (2, string("WrapPin")),
        (3, string("WRAPPIN-GPS-QA")), (4, string("1")), (5, string("1")),
        (6, word(0xFFFB)), (7, word(0xFFFA) + word(0xFFFC)), (8, Data([0])), (9, word(0)),
        (12, string("en")), (13, string("en")),
        (16, parameter(0, word(0)) + parameter(1, string("Location Transport")) + parameter(2, Data())),
        (22, parameter(0, word(0)) + parameter(1, string("GPS")) + parameter(17, Data()) + parameter(18, Data())),
    ])

    private static func parameter(_ identifier: Int, _ content: Data) -> Data {
        word(content.count + 4) + word(identifier) + content
    }

    private static func string(_ text: String) -> Data { Data(text.utf8) + Data([0]) }
}

func word(_ value: Int) -> Data {
    Data([UInt8(truncatingIfNeeded: value >> 8), UInt8(truncatingIfNeeded: value)])
}

enum EGM96Geoid {
    // 30-degree global EGM96 geoid undulation grid in metres (90N to 90S, 180W to 180E).
    private static let grid: [[Double]] = [
        [13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13, 13],
        [12, 16, -24, -38, 12, 58, 45, 22, -4, -30, -20, 12, 12],
        [-8, -14, -36, -28, -42, 34, 42, 22, -26, -34, 10, 26, -8],
        [14, -8, -18, 14, -8, 10, 20, -14, -52, -74, 58, 72, 14],
        [22, 6, -4, 18, 12, 6, 18, 28, 14, -26, -12, 36, 22],
        [-18, -28, -24, 16, 24, 8, 16, 28, 36, -10, -40, -34, -18],
        [-30, -30, -30, -30, -30, -30, -30, -30, -30, -30, -30, -30, -30],
    ]

    static func separation(latitude: Double, longitude: Double) -> Double {
        let clampedLat = min(90, max(-90, latitude))
        var lon = longitude.truncatingRemainder(dividingBy: 360)
        if lon < -180 { lon += 360 }
        if lon > 180 { lon -= 360 }

        let rowPos = (90 - clampedLat) / 30.0
        let colPos = (lon + 180) / 30.0
        let r0 = min(5, max(0, Int(floor(rowPos))))
        let c0 = min(11, max(0, Int(floor(colPos))))
        let rf = rowPos - Double(r0)
        let cf = colPos - Double(c0)

        let top = grid[r0][c0] * (1 - cf) + grid[r0][c0 + 1] * cf
        let bottom = grid[r0 + 1][c0] * (1 - cf) + grid[r0 + 1][c0 + 1] * cf
        return ((top * (1 - rf) + bottom * rf) * 10).rounded() / 10
    }
}

struct AccessoryNMEATelemetry {
    let satellites: Int
    let hdop: Double

    static func synthesized(at date: Date, confirmed: Bool = true) -> Self {
        if !confirmed {
            // High-confidence acquisition values so locationd prefers the external
            // MFi accessory over cached internal Wi-Fi/Cell/GNSS fixes (Reloc pattern).
            return Self(satellites: 12, hdop: 0.5)
        }
        let t = date.timeIntervalSince1970
        let satWave = sin(t * 0.07) + 0.5 * cos(t * 0.19)
        let satellites = max(9, min(12, Int((10.8 + satWave * 1.1).rounded())))
        let hdopRaw = 0.65 - satWave * 0.10 + 0.05 * sin(t * 0.31)
        let hdop = (max(0.5, min(0.9, hdopRaw)) * 10).rounded() / 10
        return Self(satellites: satellites, hdop: hdop)
    }

    static func subtleDrift(around coordinate: CLLocationCoordinate2D, at date: Date) -> CLLocationCoordinate2D {
        let t = date.timeIntervalSince1970
        // Smooth organic +-0.45 m drift using incommensurate frequencies.
        let northMetres = 0.30 * sin(t * 0.23) + 0.15 * cos(t * 0.61)
        let eastMetres = 0.30 * cos(t * 0.19) + 0.15 * sin(t * 0.53)
        let latOffset = northMetres / 111_320.0
        let cosLat = max(0.05, cos(coordinate.latitude * .pi / 180))
        let lonOffset = eastMetres / (111_320.0 * cosLat)
        return CLLocationCoordinate2D(
            latitude: min(89.9999, max(-89.9999, coordinate.latitude + latOffset)),
            longitude: coordinate.longitude + lonOffset
        )
    }
}

func accessoryNMEASentence(
    _ id: Int, coordinate: CLLocationCoordinate2D, altitude: Double, date: Date, valid: Bool = true,
    speedMetresPerSecond: Double = 0, courseDegrees: Double = 0,
    telemetry: AccessoryNMEATelemetry? = nil, fixQuality: Int = 2
) -> Data {
    let locale = Locale(identifier: "en_US_POSIX")
    func position(_ value: Double, width: Int) -> String {
        let minuteUnits = Int((abs(value) * 600_000).rounded())
        return String(format: "%0*d%02d.%04d", locale: locale, width, minuteUnits / 600_000,
                      minuteUnits % 600_000 / 10_000, minuteUnits % 10_000)
    }
    let formatter = DateFormatter()
    formatter.locale = locale
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "HHmmss.SS"
    let time = formatter.string(from: date)
    formatter.dateFormat = "ddMMyy"
    let day = formatter.string(from: date)
    if !valid {
        // Standard NMEA-0183 void fix (GGA quality=0 / RMC status=V) used for
        // Kalman filter reset on jumps and clean accessory detachment on stop.
        let body = id == 1
            ? "GPGGA,\(time),0000.0000,N,00000.0000,E,0,00,99.9,0.0,M,0.0,M,,"
            : "GPRMC,\(time),V,,,,,0.0,0.0,\(day),,,N"
        let checksum = String(format: "%02X", body.utf8.reduce(0, ^))
        return Data("$\(body)*\(checksum)\r\n".utf8) + Data([0])
    }
    let coordinateFields = "\(position(coordinate.latitude, width: 2)),\(coordinate.latitude < 0 ? "S" : "N"),\(position(coordinate.longitude, width: 3)),\(coordinate.longitude < 0 ? "W" : "E")"
    let height = String(format: "%.1f", locale: locale, altitude)
    let geoid = String(format: "%.1f", locale: locale, EGM96Geoid.separation(latitude: coordinate.latitude, longitude: coordinate.longitude))
    let signal = telemetry ?? AccessoryNMEATelemetry.synthesized(at: date)
    let quality = max(1, min(8, fixQuality))
    let rmcMode = quality == 2 ? "D" : "A"
    let satField = String(format: "%02d", locale: locale, signal.satellites)
    let hdopField = String(format: "%.1f", locale: locale, signal.hdop)
    let speed = String(format: "%.1f", locale: locale, max(0, speedMetresPerSecond) * 1.943844)
    let course = String(format: "%.1f", locale: locale, courseDegrees)
    let body = id == 1
        ? "GPGGA,\(time),\(coordinateFields),\(quality),\(satField),\(hdopField),\(height),M,\(geoid),M,,"
        : "GPRMC,\(time),A,\(coordinateFields),\(speed),\(course),\(day),,,\(rmcMode)"
    let checksum = String(format: "%02X", body.utf8.reduce(0, ^))
    return Data("$\(body)*\(checksum)\r\n".utf8) + Data([0])
}

// Retain only a category. Never put either coordinate in a failure report.
enum AccessoryFixIssue: String {
    case noUpdate, oldUpdate, sourceUnknown, software, notAccessory, uncertainty, offTarget, awaitingSecondFix

    var description: String {
        switch self {
        case .noUpdate: String(localized: "No location update followed the request.")
        case .oldUpdate: String(localized: "Only stale location updates were available.")
        case .sourceUnknown: String(localized: "The location source was unavailable.")
        case .software: String(localized: "The latest location came from software simulation.")
        case .notAccessory: String(localized: "The latest location did not come from the accessory.")
        case .uncertainty: String(localized: "The reported horizontal uncertainty exceeds 50 m.")
        case .offTarget: String(localized: "The accessory location is outside the target tolerance.")
        case .awaitingSecondFix: String(localized: "Waiting for a second destination fix.")
        }
    }
}

struct AccessoryGPSFixRequest {
    let target: CLLocation
    let previousTarget: CLLocation?
    let revision: UInt64
    var firstSentAt: Date?
    var isArrival = false
    var firstMatchingSample: Date?
    var previousReport: CLLocation?

    static let maxHorizontalAccuracy = 50.0
    static let stationaryMatchRadius = 25.0

    func confirms(_ location: CLLocation, producedByAccessory: Bool, now: Date = .now) -> Bool {
        guard let firstSentAt, producedByAccessory,
              Self.isFresh(location, maximumAccuracy: Self.maxHorizontalAccuracy, now: now),
              location.timestamp >= firstSentAt else { return false }
        let error = location.distance(from: target)
        if isArrival {
            guard error < 3 else { return false }
            // A small overshoot can be closer to the destination even if the final
            // step is shorter than twice the GPS error. Reject the previous fix
            // and midpoint ties, including an unconfirmed penultimate send.
            for previous in [previousTarget, previousReport].compactMap({ $0 }) {
                let separation = previous.distance(from: target)
                guard separation > 0.01 else { continue }
                guard error < location.distance(from: previous),
                      error <= max(0.75, separation / 2) else { return false }
            }
            return true
        }
        if let previousTarget {
            let separation = previousTarget.distance(from: target)
            if separation > 0.01 {
                guard error < location.distance(from: previousTarget) else { return false }
                return error < min(Self.stationaryMatchRadius, max(0.75, separation / 2))
            }
        }
        return error < Self.stationaryMatchRadius
    }

    func rejection(for location: CLLocation, accessory: Bool?, software: Bool?, now: Date) -> AccessoryFixIssue? {
        guard let firstSentAt else { return .noUpdate }
        guard location.timestamp >= firstSentAt, (-1...10).contains(now.timeIntervalSince(location.timestamp))
        else { return .oldUpdate }
        if software == true { return .software }
        guard let accessory else { return .sourceUnknown }
        if !accessory { return .notAccessory }
        guard (0...Self.maxHorizontalAccuracy).contains(location.horizontalAccuracy) else { return .uncertainty }
        return confirms(location, producedByAccessory: true, now: now) ? nil : .offTarget
    }

    mutating func accept(_ location: CLLocation, producedByAccessory: Bool, now: Date = .now) -> Bool {
        guard confirms(location, producedByAccessory: producedByAccessory, now: now) else {
            firstMatchingSample = nil
            return false
        }
        guard isArrival else { return true }
        if let firstMatchingSample, now.timeIntervalSince(firstMatchingSample) <= 6 {
            return location.timestamp > firstMatchingSample
        }
        firstMatchingSample = location.timestamp
        return false
    }

    static func holdsPosition(_ location: CLLocation, near target: CLLocation, now: Date = .now) -> Bool {
        isFresh(location, maximumAccuracy: Self.maxHorizontalAccuracy, now: now) &&
            location.distance(from: target) < Self.stationaryMatchRadius
    }

    static func confirmsRestoration(
        _ location: CLLocation, after stoppedAt: Date, producedByAccessory: Bool?,
        simulatedBySoftware: Bool?, now: Date = .now
    ) -> Bool {
        producedByAccessory == false && simulatedBySoftware == false &&
            location.timestamp >= stoppedAt && isFresh(location, maximumAccuracy: 100, now: now)
    }

    private static func isFresh(_ location: CLLocation, maximumAccuracy: Double, now: Date) -> Bool {
        CLLocationCoordinate2DIsValid(location.coordinate) && (0...maximumAccuracy).contains(location.horizontalAccuracy) &&
            (-1...10).contains(now.timeIntervalSince(location.timestamp))
    }
}

struct AccessoryGPSRetryBudget {
    private var stableSince: ContinuousClock.Instant?
    private var lastRetry: ContinuousClock.Instant?
    private(set) var attempts = 0
    private var wasActive = false

    mutating func confirmed(at now: ContinuousClock.Instant) {
        wasActive = true
        if stableSince == nil { stableSince = now }
    }

    mutating func interrupted(at now: ContinuousClock.Instant) {
        if let stableSince, now - stableSince >= .seconds(60) { attempts = 0 }
        stableSince = nil
    }

    mutating func retryDelay(at now: ContinuousClock.Instant) -> Duration? {
        interrupted(at: now)
        guard attempts < (wasActive ? 2 : 1) else { return nil }
        attempts += 1
        // Space actual connection attempts, including across a short relock.
        let delay = max(Duration.seconds(attempts), lastRetry.map { ($0 + .seconds(90)) - now } ?? .zero)
        lastRetry = now + delay
        return delay
    }

    mutating func didRetry(at now: ContinuousClock.Instant) { lastRetry = now }
}

struct AccessoryGPSTrackingWatchdog {
    enum Motion {
        case stationary, walking, cycling, driving

        init(moving: Bool, speed: Double) {
            if !moving { self = .stationary }
            else if speed < 3 { self = .walking }
            else if speed < 10 { self = .cycling }
            else { self = .driving }
        }

        // Moving faster increases the distance covered without a verified point.
        // Shorten the time budget instead of widening the acceptance radius.
        var silence: Duration {
            switch self {
            case .stationary: .seconds(25)
            case .walking: .seconds(5)
            case .cycling: .seconds(4)
            case .driving: .seconds(3)
            }
        }
        var recovery: Duration {
            switch self {
            case .stationary: .seconds(35)
            case .walking: .seconds(9)
            case .cycling: .seconds(7)
            case .driving: .seconds(6)
            }
        }
    }

    enum Action { case none, refresh, verify }
    private var lastMatch: ContinuousClock.Instant
    private var lastFreshUpdate: ContinuousClock.Instant
    private var lastSample: Date?
    private var refreshedAt: ContinuousClock.Instant?
    var isRefreshing: Bool { refreshedAt != nil }
    private(set) var misses = 0
    private(set) var otherSourceCount = 0

    init(at now: ContinuousClock.Instant) {
        lastMatch = now
        lastFreshUpdate = now
    }

    mutating func observe(_ timestamp: Date, matched: Bool, external: Bool,
                          at now: ContinuousClock.Instant) {
        guard lastSample.map({ timestamp > $0 }) ?? true else { return }
        lastSample = timestamp
        lastFreshUpdate = now
        if matched {
            lastMatch = now
            misses = 0
            otherSourceCount = 0
            refreshedAt = nil
        } else {
            misses += 1
            otherSourceCount = external ? 0 : otherSourceCount + 1
        }
    }

    mutating func refreshed(at now: ContinuousClock.Instant) { refreshedAt = now }

    func action(at now: ContinuousClock.Instant, motion: Motion, paused: Bool) -> Action {
        let silence = now - lastFreshUpdate
        let gap = now - lastMatch
        let drift = otherSourceCount >= 2 || misses >= 3
        let moving = motion != .stationary
        // A slow callback, an isolated outlier and a stream stuck at an old
        // coordinate are different. Repeated timer ticks never count as fixes.
        let sustained = drift && gap >= .seconds(2)
        let refresh = paused || sustained || silence >= motion.silence ||
            (moving && gap >= motion.silence) || gap >= motion.recovery
        guard refresh else { return .none }
        guard let refreshedAt else { return .refresh }
        // Give even a newly resumed process time to obtain a fresh reading.
        guard now - refreshedAt >= .seconds(2) else { return .none }
        if (drift && gap >= .seconds(6)) || gap >= motion.recovery { return .verify }
        return .none
    }
}

/// Detects iOS `locationd` `@ClxADL` dead-reckoning propagation when `CLNmeaScreener`
/// silently rejects external NMEA: `isProducedByAccessory` stays true at a frozen coordinate
/// while `verticalAccuracy` inflates monotonically (~0.5 m/s) past 20 m (Reloc pattern).
struct AccessoryGPSDeadReckoningDetector {
    private var lastCoordinate: CLLocationCoordinate2D?
    private var lastVerticalAccuracy: Double?
    private(set) var consecutiveIncreases = 0
    private(set) var isFrozen = false

    mutating func reset() {
        lastCoordinate = nil
        lastVerticalAccuracy = nil
        consecutiveIncreases = 0
        isFrozen = false
    }

    mutating func observe(
        coordinate: CLLocationCoordinate2D,
        verticalAccuracy: Double,
        isProducedByAccessory: Bool,
        moving: Bool
    ) -> Bool {
        guard isProducedByAccessory else {
            reset()
            return false
        }
        let movedMetres: Double
        if let prev = lastCoordinate {
            movedMetres = CLLocation(latitude: prev.latitude, longitude: prev.longitude)
                .distance(from: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude))
        } else {
            movedMetres = 0
        }
        let moveFloor = moving ? 0.5 : 1.5
        if movedMetres >= moveFloor {
            consecutiveIncreases = 0
        } else if verticalAccuracy >= 0, let prevVert = lastVerticalAccuracy {
            if verticalAccuracy > prevVert + 0.05 {
                consecutiveIncreases += 1
            } else if verticalAccuracy < prevVert - 0.1 {
                consecutiveIncreases = 0
            }
        }
        lastVerticalAccuracy = verticalAccuracy >= 0 ? verticalAccuracy : nil
        lastCoordinate = coordinate
        isFrozen = consecutiveIncreases >= 6 && verticalAccuracy >= 20.0
        return isFrozen
    }
}

/// Privacy-safe protocol timeline entry (never stores coordinates, addresses, or credentials).
struct AccessoryGPSEvent: Identifiable, Sendable {
    let id = UUID()
    let elapsedSeconds: Double
    let name: String
    let detail: String

    var formattedLine: String {
        let time = String(format: "+%05.1fs", elapsedSeconds)
        return detail.isEmpty ? "\(time) \(name)" : "\(time) \(name) (\(detail))"
    }
}
#endif

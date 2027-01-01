#if os(iOS) && !targetEnvironment(simulator)
import CoreLocation
import Darwin
import Foundation
import ObjectiveC.runtime

@MainActor
final class VirtualAccessoryConnection {
    enum Event {
        case payload(Data), tick
    }

    private typealias DataHandler = @convention(block) (NSString?, NSString?, NSData?) -> Void
    private typealias Shared = @convention(c) (AnyObject, Selector) -> Unmanaged<AnyObject>?
    private typealias Create = @convention(c) (AnyObject, Selector, Int32, NSString) -> Unmanaged<NSString>?
    private typealias AddEndpoint = @convention(c) (AnyObject, Selector, Int32, Int32, NSString, DataHandler, NSString, Bool) -> Unmanaged<NSString>?
    private typealias Update = @convention(c) (AnyObject, Selector, NSString) -> Bool
    private typealias Submit = @convention(c) (AnyObject, Selector, NSData, NSString) -> Bool

    private static let framework = dlopen("/System/Library/PrivateFrameworks/CoreAccessories.framework/CoreAccessories", RTLD_NOW | RTLD_LOCAL)

    private let client: AnyObject
    private let connection: NSString
    private var endpoint: NSString?
    private let publishMethod: (Selector, Update)
    private let sendMethod: (Selector, Submit)
    private let dropEndpoint: (Selector, Update)
    private let dropConnection: (Selector, Update)
    private var closed = false
    let events: AsyncThrowingStream<Event, Error>
    private let continuation: AsyncThrowingStream<Event, Error>.Continuation

    init() throws {
        guard !LocationMethod.accessoryRestricted else { throw AccessorySetupError(.restricted) }
        guard Self.framework != nil else { throw AccessorySetupError(.framework) }
        guard let classObject = NSClassFromString("ACCTransportClient") else {
            throw AccessorySetupError(.clientClass)
        }
        let get = try Self.method(classObject, "sharedClient", ["@"], Shared.self)
        guard let client = get.1(classObject, get.0)?.takeUnretainedValue() else { throw AccessorySetupError(.client) }
        let create = try Self.method(client, "createConnectionWithType:andIdentifier:", ["@", "i", "@"], Create.self)
        let add = try Self.method(client, "createEndpointWithTransportType:andProtocol:andIdentifier:andDataOutHandler:forConnectionWithUUID:publishConnection:",
                                  ["@", "i", "i", "@", "@?", "@", "B"], AddEndpoint.self)
        publishMethod = try Self.method(client, "publishConnectionWithUUID:", ["B", "@"], Update.self)
        sendMethod = try Self.method(client, "processIncomingData:forEndpointWithUUID:", ["B", "@", "@"], Submit.self)
        dropEndpoint = try Self.method(client, "destroyEndpointWithUUID:", ["B", "@"], Update.self)
        dropConnection = try Self.method(client, "destroyConnectionWithUUID:", ["B", "@"], Update.self)
        let identifier = "com.suversal.wrappin.gps.\(UUID().uuidString)" as NSString
        guard let connection = create.1(client, create.0, 0, identifier)?.takeUnretainedValue() else {
            throw AccessorySetupError(.connection)
        }
        self.client = client
        self.connection = connection
        let stream = AsyncThrowingStream<Event, Error>.makeStream(bufferingPolicy: .bufferingOldest(96))
        events = stream.stream
        continuation = stream.continuation
        let handler: DataHandler = { _, _, data in
            guard let data, 0 < data.length, data.length <= 64_000 else { return }
            if case .dropped = stream.continuation.yield(.payload(data as Data)) {
                stream.continuation.finish(throwing: AccessoryGPSError.protocolError)
            }
        }
        endpoint = add.1(client, add.0, 5, 4, identifier, handler, connection, false)?.takeUnretainedValue()
        guard endpoint != nil else {
            close()
            throw AccessorySetupError(.endpoint)
        }
        guard publishMethod.1(client, publishMethod.0, connection) else {
            close()
            throw AccessorySetupError(.publish)
        }
    }

    func send(_ data: Data) throws {
        guard let endpoint, !closed, sendMethod.1(client, sendMethod.0, data as NSData, endpoint) else {
            throw AccessoryGPSError.disconnected
        }
    }

    func tick() { continuation.yield(.tick) }

    func close() {
        guard !closed else { return }
        closed = true
        continuation.finish()
        if let endpoint { _ = dropEndpoint.1(client, dropEndpoint.0, endpoint) }
        _ = dropConnection.1(client, dropConnection.0, connection)
        endpoint = nil
    }

    private static func method<Function>(_ receiver: AnyObject, _ name: String, _ encoding: [String],
                                         _ type: Function.Type) throws -> (Selector, Function) {
        let selector = NSSelectorFromString(name)
        let label = String(name.prefix { $0 != ":" })
        guard let receiverClass = object_getClass(receiver),
              let method = class_getInstanceMethod(receiverClass, selector) else {
            throw AccessorySetupError(.interface, label + ".missing")
        }
        guard method_getNumberOfArguments(method) == encoding.count + 1 else {
            throw AccessorySetupError(.interface, label + ".arity")
        }
        let result = method_copyReturnType(method)
        defer { free(result) }
        guard String(cString: result) == encoding[0] else { throw AccessorySetupError(.interface, label + ".return") }
        for (index, expected) in encoding.dropFirst().enumerated() {
            guard let argument = method_copyArgumentType(method, UInt32(index + 2)) else { throw AccessorySetupError(.interface, label + ".arg\(index)") }
            defer { free(argument) }
            guard String(cString: argument) == expected else { throw AccessorySetupError(.interface, label + ".arg\(index)") }
        }
        return (selector, unsafeBitCast(method_getImplementation(method), to: type))
    }
}

@MainActor
final class AccessoryGPSConnection {
    enum Progress {
        case authenticated, subscribed, locationAcknowledged, unsubscribed
        case locationSent(revision: UInt64, date: Date)
        case tick
    }

    private let channel: VirtualAccessoryConnection
    private let identity: AccessoryGPSIdentity
    var target: CLLocationCoordinate2D
    var targetRevision: UInt64 = 0
    private var routeSpeed = 0.0
    private var courseDegrees = 0.0
    private var lastRouteUpdate: TimeInterval?
    var terrainElevation: Double?
    var microDriftEnabled = false
    private let altitude: Double
    private var nextSequence = UInt8.random(in: .min ... .max)
    private var receivedSequence: UInt8 = 0
    private var incoming = Data()
    private var controlInput = Data()
    private var outbound: [Data] = []
    private var awaiting: (frame: IAP2Frame, lastSend: TimeInterval, retries: Int)?
    private var maxPayload = IAP2Frame.maxSize - 10
    private var linked = false
    private var identified = false
    private var authenticated = false
    private var didAcknowledgeLocation = false
    private var subscribed: [Int: TimeInterval] = [:]
    private var lastSent: [Int: TimeInterval] = [:]
    private var fastUntil = 0.0
    private var coreLocationConfirmed = false
    // Reloc Kalman-reset pattern: emit one void fix (quality=0 / status=V) on
    // coordinate jumps, pause ~50 ms, then follow with 2 micro-motion packets
    // (0.4 kn) so iOS locationd's CLNMEAScreener accepts far jumps immediately.
    private var pendingKalmanReset = false
    private var kalmanResumeAt = 0.0
    private var burstMotionPacketsRemaining = 0
    private var didSendDegradedFix = false

    func markConfirmed(_ confirmed: Bool) {
        coreLocationConfirmed = confirmed
    }

    func accelerateConfirmation(seconds: TimeInterval = 12) {
        fastUntil = max(fastUntil, uptime + seconds)
        channel.tick()
    }
    private var finishDeadline: ContinuousClock.Instant?
    private var didSendInvalidFix = false
    // While Location Services is off, keep processing control traffic but never
    // emit a fix or replay an unacknowledged location from the previous epoch.
    var reportsPaused = false
    func resumeReports() throws {
        reportsPaused = false
        lastSent.removeAll()
        if awaiting != nil || !outbound.isEmpty { throw AccessoryGPSError.disconnected }
    }

    var speedMetresPerSecond: Double {
        guard let lastRouteUpdate, uptime - lastRouteUpdate < 2 else { return 0 }
        return routeSpeed
    }

    init(identity: AccessoryGPSIdentity, target: CLLocationCoordinate2D, altitude: Double) throws {
        self.identity = identity
        self.target = target
        self.altitude = altitude
        channel = try VirtualAccessoryConnection()
    }

    func finish() {
        if finishDeadline == nil { finishDeadline = ContinuousClock.now + .milliseconds(1_200) }
    }

    func haltMovement() {
        routeSpeed = 0
        courseDegrees = 0
        lastRouteUpdate = nil
    }

    func updateTarget(_ coordinate: CLLocationCoordinate2D, revision: UInt64, followsRoute: Bool,
                      resetKalman: Bool = false) {
        let now = uptime
        if followsRoute {
            let previous = target
            let from = CLLocation(latitude: previous.latitude, longitude: previous.longitude)
            let to = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
            let elapsed = max(0.5, now - (lastRouteUpdate ?? now - 1))
            routeSpeed = min(from.distance(from: to) / elapsed, 70)
            if routeSpeed > 0 {
                courseDegrees = Self.course(from: previous, to: coordinate)
            }
            lastRouteUpdate = now
        } else {
            haltMovement()
            coreLocationConfirmed = false
            if resetKalman {
                pendingKalmanReset = true
                burstMotionPacketsRemaining = max(burstMotionPacketsRemaining, 2)
            }
            // Allow the next tick to transmit the new fixed target immediately.
            lastSent.removeAll()
        }
        target = coordinate
        targetRevision = revision
        channel.tick()
    }

    private static func course(from start: CLLocationCoordinate2D, to end: CLLocationCoordinate2D) -> Double {
        let startLatitude = start.latitude * .pi / 180
        let endLatitude = end.latitude * .pi / 180
        let longitudeDelta = (end.longitude - start.longitude) * .pi / 180
        let east = sin(longitudeDelta) * cos(endLatitude)
        let north = cos(startLatitude) * sin(endLatitude) -
            sin(startLatitude) * cos(endLatitude) * cos(longitudeDelta)
        let degrees = atan2(east, north) * 180 / .pi + 360
        return ((degrees * 10).rounded() / 10).truncatingRemainder(dividingBy: 360)
    }

    private var nextTickMilliseconds: Int {
        let now = uptime
        if finishDeadline != nil || pendingKalmanReset || now < kalmanResumeAt || !authenticated || !identified || awaiting != nil {
            return 60
        }
        if !coreLocationConfirmed && now < fastUntil {
            return 120
        }
        if speedMetresPerSecond > 0 {
            return 200
        }
        return 500
    }

    func run(progress: (Progress) throws -> Void) async throws {
        let tick = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.channel.tick()
                let sleepMs = self.nextTickMilliseconds
                try? await Task.sleep(for: .milliseconds(sleepMs))
            }
        }
        defer {
            tick.cancel()
            try? channel.send(frame(flags: IAP2Frame.reset).encoded)
            channel.close()
        }

        let syncOffer = Data([1, 1]) + word(IAP2Frame.maxSize) + word(1800) + word(25) + Data([4, 1, 1, 0, 2])
        try track(frame(flags: IAP2Frame.sync, body: syncOffer))
        for try await event in channel.events {
            try Task.checkCancellation()
            if let finishDeadline,
               ContinuousClock.now >= finishDeadline || (awaiting == nil && (subscribed.isEmpty || didSendInvalidFix)) {
                return
            }
            switch event {
            case .payload(let data):
                incoming.append(data)
                while let packet = try IAP2Frame.consume(&incoming) {
                    try receive(packet, progress: progress)
                }
            case .tick:
                // Recheck authorization and pending recovery before sending another fix.
                if finishDeadline == nil {
                    try progress(.tick)
                    if reportsPaused { continue }
                    try retryIfNeeded()
                }
                if let date = try queueLocationIfDue() {
                    try transmitIfReady()
                    if finishDeadline == nil { try progress(.locationSent(revision: targetRevision, date: date)) }
                }
            }
            try transmitIfReady()
        }
        try Task.checkCancellation()
        throw AccessoryGPSError.disconnected
    }

    private var uptime: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func frame(flags: UInt8, dataChannel: UInt8 = 0, body: Data = Data()) -> IAP2Frame {
        IAP2Frame(flags: flags, sequence: nextSequence, acknowledgement: receivedSequence, channel: dataChannel, body: body)
    }

    private func track(_ packet: IAP2Frame) throws {
        try channel.send(packet.encoded)
        awaiting = (packet, uptime, 0)
    }

    private func retryIfNeeded() throws {
        guard let waiting = awaiting, uptime - waiting.lastSend >= 1.8 else { return }
        guard waiting.retries < 3 else { throw AccessoryGPSError.timeout }
        let packet = IAP2Frame(flags: waiting.frame.flags, sequence: waiting.frame.sequence,
                               acknowledgement: receivedSequence, channel: waiting.frame.channel, body: waiting.frame.body)
        try channel.send(packet.encoded)
        awaiting = (packet, uptime, waiting.retries + 1)
    }

    private func receive(_ packet: IAP2Frame, progress: (Progress) throws -> Void) throws {
        guard packet.flags & IAP2Frame.reset == 0 else { throw AccessoryGPSError.disconnected }
        if packet.flags & IAP2Frame.sync != 0 {
            if linked {
                guard receivedSequence == packet.sequence else { throw AccessoryGPSError.protocolError }
            } else {
                let offer = Array(packet.body)
                guard packet.flags & IAP2Frame.ack != 0, packet.acknowledgement == nextSequence,
                      offer.count >= 13, offer[0] == 1, offer[1] > 0, (offer.count - 10).isMultiple(of: 3),
                      stride(from: 10, to: offer.count, by: 3).contains(where: { offer[$0...($0 + 2)].elementsEqual([1, 0, 2]) }) else {
                    throw AccessoryGPSError.protocolError
                }
                maxPayload = min(IAP2Frame.maxSize, Int(offer[2]) * 256 + Int(offer[3])) - 10
                guard maxPayload >= 64 else { throw AccessoryGPSError.protocolError }
                linked = true
                receivedSequence = packet.sequence
                awaiting = nil
            }
            try channel.send(frame(flags: IAP2Frame.ack).encoded)
            return
        }
        guard linked else { return }
        if packet.flags & IAP2Frame.ack != 0, let waiting = awaiting, packet.acknowledgement == waiting.frame.sequence {
            if waiting.frame.body.starts(with: [0x40, 0x40]),
               waiting.frame.body.count >= 6,
               waiting.frame.body.dropFirst(4).prefix(2).elementsEqual([0xFF, 0xFB]),
               !didAcknowledgeLocation {
                didAcknowledgeLocation = true
                try progress(.locationAcknowledged)
            }
            awaiting = nil
        }
        guard !packet.body.isEmpty, packet.flags & 0x20 == 0 else { return }
        guard packet.channel == 1 else { throw AccessoryGPSError.protocolError }
        if packet.sequence == receivedSequence &+ 1 {
            receivedSequence = packet.sequence
            controlInput.append(packet.body)
        }
        try channel.send(frame(flags: IAP2Frame.ack).encoded)
        while let control = try IAP2Control.consume(&controlInput) { try handle(control, progress: progress) }
    }

    private func handle(_ control: IAP2Control, progress: (Progress) throws -> Void) throws {
        switch control.message {
        case 0x1D00: try queue(.identification)
        case 0x1D02:
            identified = true
        case 0x1D03: throw AccessoryGPSError.protocolError
        case 0xAA00: try queue(IAP2Control(message: 0xAA01, parameters: [(0, identity.certificate)]))
        case 0xAA02:
            let challenges = control.parameters.filter { $0.id == 0 }
            guard challenges.count == 1 else { throw AccessoryGPSError.authentication }
            let signature = try identity.sign(challenges[0].data)
            try queue(IAP2Control(message: 0xAA03, parameters: [(0, signature)]))
        case 0xAA04: throw AccessoryGPSError.authentication
        case 0xAA05:
            authenticated = true
            try progress(.authenticated)
        case 0xFFFA:
            subscribed.removeAll()
            lastSent.removeAll()
            pendingKalmanReset = false
            burstMotionPacketsRemaining = 0
            for parameter in control.parameters where (parameter.id == 1 || parameter.id == 2) && parameter.data.isEmpty {
                subscribed[parameter.id] = 0.25
            }
            for parameter in control.parameters where parameter.data.count == 4 {
                let id = parameter.id - 0x8000
                if subscribed[id] != nil {
                    let milliseconds = parameter.data.reduce(0) { ($0 << 8) | Int($1) }
                    subscribed[id] = max(0.2, TimeInterval(milliseconds) / 1_000)
                }
            }
            fastUntil = max(fastUntil, uptime + 15)
            try progress(subscribed.isEmpty ? .unsubscribed : .subscribed)
        case 0xFFFC:
            subscribed.removeAll()
            try progress(.unsubscribed)
        default: break
        }
    }

    private func queue(_ message: IAP2Control) throws {
        let data = message.encoded
        let fragments = Array(stride(from: 0, to: data.count, by: maxPayload))
        guard outbound.count + fragments.count <= 96 else { throw AccessoryGPSError.protocolError }
        outbound.append(contentsOf: fragments.map { data.subdata(in: $0..<min($0 + maxPayload, data.count)) })
    }

    private func queueLocationIfDue() throws -> Date? {
        guard authenticated, identified, awaiting == nil, outbound.isEmpty, !didSendInvalidFix else { return nil }
        guard !subscribed.isEmpty else { return nil }
        let now = uptime
        let isValid = finishDeadline == nil
        let sortedIDs = subscribed.keys.sorted()

        // Graceful stop step 1: emit a degraded-accuracy fix (HDOP 35.0, quality 1, 4 sats)
        // before the void fix so indoor Wi-Fi/Cell immediately outranks the accessory cache.
        if !isValid && !didSendDegradedFix {
            didSendDegradedFix = true
            let date = Date()
            let degraded = AccessoryNMEATelemetry(satellites: 4, hdop: 35.0)
            let fields = sortedIDs.map {
                (0, accessoryNMEASentence($0, coordinate: target, altitude: terrainElevation ?? altitude, date: date, valid: true,
                                          speedMetresPerSecond: 0, courseDegrees: 0, telemetry: degraded, fixQuality: 1))
            }
            try queue(IAP2Control(message: 0xFFFB, parameters: fields))
            return nil
        }

        // Kalman filter reset on jump: emit one void fix (quality=0 / status=V)
        // and wait 50 ms before streaming the new coordinate with micro-motion burst.
        if isValid && pendingKalmanReset {
            pendingKalmanReset = false
            kalmanResumeAt = now + 0.05
            lastSent.removeAll()
            let date = Date()
            let fields = sortedIDs.map {
                (0, accessoryNMEASentence($0, coordinate: target, altitude: terrainElevation ?? altitude, date: date, valid: false))
            }
            try queue(IAP2Control(message: 0xFFFB, parameters: fields))
            return nil
        }
        if isValid && now < kalmanResumeAt { return nil }

        let accelerating = !coreLocationConfirmed && now < fastUntil
        // A fixed retarget keeps the same authenticated subscription. Honour
        // each requested minimum interval, including during a short burst.
        let cadence = accelerating ? 0.25 : 0.5
        let due = sortedIDs.filter {
            !isValid || now - (lastSent[$0] ?? -.infinity) >= max(cadence, subscribed[$0, default: 1])
        }
        guard !due.isEmpty else { return nil }
        // Emit all subscribed NMEA sentences together with a matching timestamp
        // so iOS locationd receives a coherent GGA+RMC pair on jumps.
        let batch = (accelerating || !isValid) ? sortedIDs : due
        // Floor to centiseconds (10 ms) to match NMEA HHmmss.SS precision so
        // firstSentAt is never ahead of the formatted NMEA timestamp.
        let rawNow = Date().timeIntervalSince1970
        let date = Date(timeIntervalSince1970: floor(rawNow * 100) / 100)
        var speed = speedMetresPerSecond
        if isValid && burstMotionPacketsRemaining > 0 {
            burstMotionPacketsRemaining -= 1
            // Reloc pattern: 0.4 kn (~0.21 m/s) micro-motion pulse right after a jump
            // helps locationd accept the new coordinate instead of discarding it.
            if speed < 0.21 { speed = 0.21 }
        }
        let shouldDrift = isValid && microDriftEnabled && coreLocationConfirmed && !accelerating && speed == 0
        let reportCoordinate = shouldDrift ? AccessoryNMEATelemetry.subtleDrift(around: target, at: date) : target
        let telemetry = AccessoryNMEATelemetry.synthesized(at: date, confirmed: coreLocationConfirmed)
        let fields = batch.map {
            (0, accessoryNMEASentence($0, coordinate: reportCoordinate, altitude: terrainElevation ?? altitude, date: date, valid: isValid,
                                      speedMetresPerSecond: speed, courseDegrees: speed > 0 ? courseDegrees : 0,
                                      telemetry: telemetry, fixQuality: 2))
        }
        try queue(IAP2Control(message: 0xFFFB, parameters: fields))
        for id in batch { lastSent[id] = now }
        didSendInvalidFix = !isValid
        return date
    }

    private func transmitIfReady() throws {
        guard !reportsPaused, linked, awaiting == nil, !outbound.isEmpty else { return }
        nextSequence &+= 1
        try track(frame(flags: IAP2Frame.ack, dataChannel: 1, body: outbound.removeFirst()))
    }
}
#endif

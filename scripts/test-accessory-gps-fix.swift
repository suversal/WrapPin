import CoreLocation
import Foundation

// Compile alongside WrapPin/Services/AccessoryGPSProtocol.swift.
@main
struct AccessoryGPSFixTests {
    static func main() {
        let sentAt = Date(timeIntervalSince1970: 1_800_000_000)
        let now = sentAt.addingTimeInterval(1)
        let firstTarget = CLLocation(latitude: 31, longitude: 121)
        let secondTarget = CLLocation(latitude: 31.01, longitude: 121.01)
        var request = AccessoryGPSFixRequest(
            target: secondTarget, previousTarget: firstTarget, revision: 2
        )

        func sample(_ coordinate: CLLocationCoordinate2D, age: TimeInterval = 0, accuracy: Double = 3) -> CLLocation {
            CLLocation(coordinate: coordinate, altitude: 0, horizontalAccuracy: accuracy,
                       verticalAccuracy: -1, timestamp: sentAt.addingTimeInterval(age))
        }

        let secondFix = sample(secondTarget.coordinate, age: 1)
        precondition(!request.confirms(secondFix, producedByAccessory: true, now: now))
        request.firstSentAt = sentAt
        precondition(!request.confirms(sample(firstTarget.coordinate, age: 1), producedByAccessory: true, now: now))
        precondition(!request.confirms(sample(secondTarget.coordinate, age: -1), producedByAccessory: true, now: now))
        precondition(!request.confirms(sample(secondTarget.coordinate, accuracy: -1), producedByAccessory: true, now: now))
        precondition(!request.confirms(sample(secondTarget.coordinate, accuracy: 1000), producedByAccessory: true, now: now))
        precondition(!request.confirms(secondFix, producedByAccessory: false, now: now))
        precondition(request.confirms(secondFix, producedByAccessory: true, now: now))
        precondition(!request.confirms(secondFix, producedByAccessory: true, now: now.addingTimeInterval(12)))
        let third = CLLocation(latitude: 31.02, longitude: 121.02)
        let thirdSentAt = now.addingTimeInterval(1)
        let thirdRequest = AccessoryGPSFixRequest(
            target: third, previousTarget: secondTarget, revision: 3, firstSentAt: thirdSentAt
        )
        precondition(!thirdRequest.confirms(secondFix, producedByAccessory: true, now: thirdSentAt))
        precondition(thirdRequest.confirms(sample(third.coordinate, age: 2), producedByAccessory: true, now: thirdSentAt))

        let nearbyTarget = CLLocation(latitude: 31.0001, longitude: 121)
        let nearbyUpdate = AccessoryGPSFixRequest(
            target: nearbyTarget, previousTarget: firstTarget, revision: 3, firstSentAt: sentAt
        )
        precondition(!nearbyUpdate.confirms(sample(firstTarget.coordinate), producedByAccessory: true, now: now))
        precondition(nearbyUpdate.confirms(sample(nearbyTarget.coordinate), producedByAccessory: true, now: now))

        // A fresh timestamp alone cannot establish progress or arrival.
        for delta in [0.000004, 0.0001, 0.00025, 0.0004] {
            let end = CLLocation(latitude: 31 + delta, longitude: 121)
            var arrival = AccessoryGPSFixRequest(target: end, previousTarget: firstTarget,
                                                revision: 4, firstSentAt: sentAt, isArrival: true)
            precondition(!arrival.accept(sample(firstTarget.coordinate), producedByAccessory: true, now: now))
            let first = sample(end.coordinate, age: 0.1)
            precondition(!arrival.accept(first, producedByAccessory: true, now: now))
            precondition(!arrival.accept(first, producedByAccessory: true, now: now))
            precondition(!arrival.accept(sample(end.coordinate, age: 0.2, accuracy: 60), producedByAccessory: true, now: now))
            precondition(!arrival.accept(sample(end.coordinate, age: 0.3), producedByAccessory: true, now: now))
            precondition(arrival.accept(sample(end.coordinate, age: 0.5), producedByAccessory: true, now: now))
        }

        // A 0.6 m last step with a stable 0.5 m overshoot used to be rejected
        // by the half-step radius. Neither the old point nor the midpoint suffices.
        let tinyEnd = CLLocation(latitude: 31.0000054, longitude: 121)
        var tiny = AccessoryGPSFixRequest(target: tinyEnd, previousTarget: firstTarget,
                                          revision: 5, firstSentAt: sentAt, isArrival: true)
        let shortOfEnd = CLLocationCoordinate2D(latitude: 31.000002, longitude: 121)
        let beyondEnd = CLLocationCoordinate2D(latitude: 31.0000099, longitude: 121)
        precondition(!tiny.accept(sample(firstTarget.coordinate), producedByAccessory: true, now: now))
        precondition(!tiny.accept(sample(shortOfEnd), producedByAccessory: true, now: now))
        precondition(!tiny.accept(sample(beyondEnd, age: 0.3), producedByAccessory: true, now: now))
        precondition(!tiny.accept(sample(beyondEnd, age: 0.3), producedByAccessory: true, now: now))
        precondition(tiny.accept(sample(beyondEnd, age: 0.9), producedByAccessory: true, now: now))
        tiny.previousReport = CLLocation(latitude: beyondEnd.latitude, longitude: 121)
        precondition(!tiny.confirms(sample(beyondEnd), producedByAccessory: true, now: now))
        precondition(!AccessoryGPSFixRequest.holdsPosition(sample(firstTarget.coordinate), near: secondTarget, now: now))
        precondition(!AccessoryGPSFixRequest.holdsPosition(sample(firstTarget.coordinate, accuracy: 60), near: firstTarget, now: now))
        precondition(AccessoryGPSFixRequest.holdsPosition(sample(firstTarget.coordinate), near: firstTarget, now: now))

        let tick = ContinuousClock.now
        var retries = AccessoryGPSRetryBudget()
        retries.confirmed(at: tick)
        precondition(retries.retryDelay(at: tick + .seconds(1)) == .seconds(1))
        retries.didRetry(at: tick + .seconds(2))
        retries.confirmed(at: tick + .seconds(2))
        precondition(retries.retryDelay(at: tick + .seconds(3)) == .seconds(89))
        retries.didRetry(at: tick + .seconds(92))
        retries.confirmed(at: tick + .seconds(93))
        precondition(retries.retryDelay(at: tick + .seconds(94)) == nil)
        retries.confirmed(at: tick + .seconds(95))
        precondition(retries.retryDelay(at: tick + .seconds(156)) == .seconds(26))
        var initial = AccessoryGPSRetryBudget()
        precondition(initial.retryDelay(at: tick) == .seconds(1))
        precondition(initial.retryDelay(at: tick + .seconds(40)) == nil)

        typealias Watch = AccessoryGPSTrackingWatchdog
        var watchdog = Watch(at: tick)
        watchdog.observe(sentAt, matched: true, external: true, at: tick)
        watchdog.observe(sentAt, matched: false, external: false, at: tick + .seconds(5))
        precondition(watchdog.misses == 0)
        for t in [3, 6, 10, 24] {
            precondition(watchdog.action(at: tick + .seconds(t), motion: .stationary, paused: false) == .none)
        }
        precondition(watchdog.action(at: tick + .seconds(25), motion: .stationary, paused: false) == .refresh)
        watchdog.refreshed(at: tick + .seconds(25))
        precondition(watchdog.action(at: tick + .seconds(34), motion: .stationary, paused: false) == .none)
        precondition(watchdog.action(at: tick + .seconds(35), motion: .stationary, paused: false) == .verify)
        watchdog.observe(now, matched: true, external: true, at: tick + .seconds(36))
        precondition(!watchdog.isRefreshing && watchdog.misses == 0)
        for external in [false, true] {
            var drift = Watch(at: tick)
            let limit = external ? 3 : 2
            for i in 1...limit {
                let time = tick + .seconds(i)
                drift.observe(sentAt.addingTimeInterval(Double(i)), matched: false, external: external, at: time)
                precondition(drift.action(at: time, motion: .stationary, paused: false) == (i < limit ? .none : .refresh))
            }
            drift.refreshed(at: tick + .seconds(limit))
            precondition(drift.action(at: tick + .seconds(6), motion: .stationary, paused: false) == .verify)
            drift.observe(sentAt.addingTimeInterval(7), matched: true, external: true, at: tick + .seconds(7))
            precondition(drift.action(at: tick + .seconds(8), motion: .stationary, paused: false) == .none)
        }
        for (speed, refresh, verify) in [(1.4, 5, 9), (5.0, 4, 7), (15.0, 3, 6)] {
            var moving = Watch(at: tick)
            let motion = Watch.Motion(moving: true, speed: speed)
            precondition(moving.action(at: tick + .seconds(refresh - 1), motion: motion, paused: false) == .none)
            precondition(moving.action(at: tick + .seconds(refresh), motion: motion, paused: false) == .refresh)
            moving.refreshed(at: tick + .seconds(refresh))
            precondition(moving.action(at: tick + .seconds(verify), motion: motion, paused: false) == .verify)
        }
        print("Stationary silence, source and drift hysteresis, movement speed tiers and cooldown passed")

        for (accessory, software): (Bool?, Bool?) in [(nil, false), (false, nil), (true, false), (false, true)] {
            precondition(!AccessoryGPSFixRequest.confirmsRestoration(
                secondFix, after: sentAt, producedByAccessory: accessory, simulatedBySoftware: software, now: now
            ))
        }
        precondition(AccessoryGPSFixRequest.confirmsRestoration(
            secondFix, after: sentAt, producedByAccessory: false, simulatedBySoftware: false, now: now
        ))

        func fields(_ id: Int, valid: Bool, speed: Double = 0, course: Double = 0) -> [Substring] {
            let sentence = accessoryNMEASentence(id, coordinate: firstTarget.coordinate,
                                                 altitude: 4, date: sentAt, valid: valid,
                                                 speedMetresPerSecond: speed, courseDegrees: course)
            precondition(sentence.suffix(3) == Data([13, 10, 0]))
            let value = String(decoding: sentence.dropLast(3), as: UTF8.self)
            let parts = value.dropFirst().split(separator: "*")
            precondition(parts.count == 2)
            precondition(UInt8(parts[1], radix: 16) == parts[0].utf8.reduce(0, ^))
            return parts[0].split(separator: ",", omittingEmptySubsequences: false)
        }

        precondition(fields(1, valid: true)[6] == "2")
        precondition(fields(1, valid: false)[6] == "0")
        precondition(fields(2, valid: true)[2] == "A")
        precondition(fields(2, valid: true).last == "D")
        precondition(fields(2, valid: false)[2] == "V")
        precondition(fields(2, valid: true, speed: 5, course: 42)[7...8].elementsEqual(["9.7", "42.0"]))
        precondition(fields(2, valid: false, speed: 5, course: 42)[7...8].elementsEqual(["0.0", "0.0"]))
        let paris = CLLocation(latitude: 48.8584, longitude: 2.2945)
        let req = AccessoryGPSFixRequest(target: paris, previousTarget: firstTarget, revision: 9, firstSentAt: sentAt)
        let fresh = sample(paris.coordinate)
        precondition(req.rejection(for: fresh, accessory: true, software: false, now: now) == nil)
        precondition(req.rejection(for: fresh, accessory: false, software: false, now: now) == .notAccessory)
        precondition(req.rejection(for: fresh, accessory: nil, software: false, now: now) == .sourceUnknown)
        precondition(req.rejection(for: fresh, accessory: true, software: true, now: now) == .software)
        precondition(req.rejection(for: sample(firstTarget.coordinate), accessory: true, software: false, now: now) == .offTarget)
        precondition(req.rejection(for: sample(paris.coordinate, accuracy: 60), accessory: true, software: false, now: now) == .uncertainty)
        precondition(req.rejection(for: sample(paris.coordinate, age: -1), accessory: true, software: false, now: now) == .oldUpdate)
        for id in [1, 2] {
            let data = accessoryNMEASentence(id, coordinate: paris.coordinate, altitude: 30, date: now)
            precondition(String(decoding: data, as: UTF8.self).contains("4851.5040,N,00217.6700,E"))
        }
        // Near-distance retarget (1 m): old target rejected, 0.35 m offset accepted.
        let oneMetre = CLLocation(latitude: 31.000009, longitude: 121)
        let closeReq = AccessoryGPSFixRequest(target: oneMetre, previousTarget: firstTarget, revision: 10, firstSentAt: sentAt)
        precondition(!closeReq.confirms(sample(firstTarget.coordinate), producedByAccessory: true, now: now))
        precondition(closeReq.confirms(sample(CLLocationCoordinate2D(latitude: 31.000012, longitude: 121)), producedByAccessory: true, now: now))
        // EGM96 geoid undulation and synthesized telemetry sanity checks.
        precondition(EGM96Geoid.separation(latitude: 48.8584, longitude: 2.2945) > 30)
        precondition(EGM96Geoid.separation(latitude: 40.7128, longitude: -74.0060) < -15)
        let drifted = AccessoryNMEATelemetry.subtleDrift(around: paris.coordinate, at: now)
        let driftDist = paris.distance(from: CLLocation(latitude: drifted.latitude, longitude: drifted.longitude))
        precondition(driftDist <= 0.7)
        let ggaFields = fields(1, valid: true)
        precondition(Int(ggaFields[7])! >= 9 && Int(ggaFields[7])! <= 12)
        precondition(Double(ggaFields[8])! >= 0.5 && Double(ggaFields[8])! <= 0.9)
        // ClxADL dead-reckoning freeze detector: 6+ rising verticalAccuracy samples >= 20 m at frozen coord.
        var detector = AccessoryGPSDeadReckoningDetector()
        for step in 0...6 {
            let frozen = detector.observe(
                coordinate: paris.coordinate,
                verticalAccuracy: 17.5 + Double(step) * 0.6,
                isProducedByAccessory: true,
                moving: false
            )
            precondition(frozen == (step >= 6))
        }
        precondition(!detector.observe(
            coordinate: CLLocationCoordinate2D(latitude: 48.8585, longitude: 2.2945),
            verticalAccuracy: 22.0,
            isProducedByAccessory: true,
            moving: false
        ))
        print("Accessory GPS: repeated updates, accuracy, loss/relock, strict restoration and NMEA checks passed.")
    }
}

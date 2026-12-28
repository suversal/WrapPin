import SwiftUI
import CoreLocation

struct JoystickView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded = false
    @State private var speed = 5.0
    @State private var cruiseVector: CGSize?
    @State private var lastHeadingVector = CGSize(width: 0, height: -40)
    @GestureState private var vector = CGSize.zero
    let map: MapViewModel

    private var activeVector: CGSize {
        hypot(vector.width, vector.height) > 4 ? vector : (cruiseVector ?? .zero)
    }

    private var isDragging: Bool {
        expanded && scenePhase == .active && hypot(vector.width, vector.height) > 4
    }

    private var isCruising: Bool {
        cruiseVector != nil
    }

    private var moving: Bool {
        (isDragging || isCruising)
            && !model.deviceSession.isBusy && !model.isStartingLocationSession && !model.isSwitchingMethod
    }

    private var headingDegrees: Int {
        let v = hypot(activeVector.width, activeVector.height) > 4 ? activeVector : lastHeadingVector
        let raw = atan2(v.width, -v.height) * 180 / .pi
        return Int((raw + 360).rounded()) % 360
    }

    private var speedSummary: String {
        if speed <= 18 {
            let minutesPerKm = 60.0 / speed
            let mins = Int(minutesPerKm)
            let secs = Int(((minutesPerKm - Double(mins)) * 60).rounded()) % 60
            return String(format: "%d km/h · %d'%02d\"", Int(speed), mins, secs)
        }
        return "\(Int(speed)) km/h"
    }

    var body: some View {
        VStack(spacing: 6) {
            if expanded {
                ZStack {
                    Circle().fill(.thinMaterial)
                    Image(systemName: "arrow.up.and.down.and.arrow.left.and.right")
                        .font(.system(size: 72, weight: .thin))
                        .foregroundStyle(.secondary.opacity(0.6))
                    if isCruising {
                        Circle()
                            .strokeBorder(.blue.opacity(0.75), lineWidth: 2)
                    }
                    Circle()
                        .fill(isCruising ? .blue : .accentColor)
                        .frame(width: 36)
                        .overlay {
                            Image(systemName: "location.north.fill")
                                .font(.caption2.bold())
                                .foregroundStyle(.white)
                                .rotationEffect(.degrees(Double(headingDegrees)))
                        }
                        .offset(activeVector)
                }
                .frame(width: 116, height: 116)
                .contentShape(Circle())
                .gesture(DragGesture(minimumDistance: 0).updating($vector) { value, state, _ in
                    let x = value.location.x - 58, y = value.location.y - 58
                    let scale = max(1, hypot(x, y) / 40)
                    state = CGSize(width: x / scale, height: y / scale)
                }.onChanged { value in
                    let x = value.location.x - 58, y = value.location.y - 58
                    let length = hypot(x, y)
                    guard length > 4 else { return }
                    let normalized = CGSize(width: x / length * 40, height: y / length * 40)
                    lastHeadingVector = normalized
                    if isCruising { cruiseVector = normalized }
                })
                .accessibilityLabel("Joystick")
                .accessibilityAction(named: "North") { nudge(0, 1) }
                .accessibilityAction(named: "South") { nudge(0, -1) }
                .accessibilityAction(named: "West") { nudge(-1, 0) }
                .accessibilityAction(named: "East") { nudge(1, 0) }

                Button {
                    if isCruising {
                        cruiseVector = nil
                        halt()
                    } else {
                        cruiseVector = lastHeadingVector
                    }
                } label: {
                    Label(
                        isCruising ? String(localized: "Stop cruise") : String(localized: "Lock heading"),
                        systemImage: isCruising ? "lock.fill" : "lock.open"
                    )
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isCruising ? .white : .blue)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(isCruising ? Color.blue : Color.blue.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.impact(weight: .light), trigger: isCruising)

                Menu {
                    Picker("Simulation speed", selection: $speed) {
                        ForEach([1.0, 3, 5, 8, 12, 20, 30, 50, 80], id: \.self) { rate in
                            Text(verbatim: "\(Int(rate)) km/h").tag(rate)
                        }
                    }
                } label: {
                    Text(verbatim: "\(speedSummary) ▾")
                        .font(.caption2.bold())
                        .monospacedDigit()
                }
            }
            Button {
                if expanded && isCruising { cruiseVector = nil; halt() }
                expanded.toggle()
            } label: {
                Image(systemName: expanded ? "xmark" : (isCruising ? "location.north.circle.fill" : "gamecontroller.fill"))
                    .frame(width: 44, height: 44)
            }.accessibilityLabel(expanded ? "Close joystick" : "Joystick")
        }
        .padding(expanded ? 8 : 0)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
        .onChange(of: scenePhase) {
            if scenePhase != .active && !isCruising { expanded = false }
        }
        .onChange(of: model.deviceSession.phase) { _, phase in
            if case .active(let point) = phase {
                if expanded {
                    map.selectedLocation = point
                    map.center(on: point)
                }
            } else if case .idle = phase {
                cruiseVector = nil
            } else if case .stopping = phase {
                cruiseVector = nil
            } else if case .failed = phase {
                cruiseVector = nil
            }
        }
        .onChange(of: moving) { if !moving { halt() } }
        .onDisappear { cruiseVector = nil; halt() }
        .task(id: moving) {
            guard moving, case .active(let start) = model.deviceSession.phase else { return }
            var cursor = start.coordinate
            while !Task.isCancelled && moving {
                let current = activeVector
                let length = hypot(current.width, current.height)
                guard length > 4 else { break }
                let throttle = isCruising && !isDragging ? 1.0 : min(1, length / 40)
                guard let next = step(from: cursor, east: current.width, north: -current.height,
                                      metres: speed / 3.6 * 0.5 * throttle) else { return }
                cursor = next
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func halt() {
#if os(iOS) && !targetEnvironment(simulator)
        if model.activeFixedCoordinateMode != nil { model.deviceSession.accessorySession?.haltMovement() }
#endif
    }

    private func nudge(_ east: Double, _ north: Double) {
        guard case .active(let start) = model.deviceSession.phase else { return }
        _ = step(from: start.coordinate, east: east, north: north, metres: speed / 3.6)
    }

    private func step(from start: CLLocationCoordinate2D, east: Double, north: Double,
                      metres: Double) -> CLLocationCoordinate2D? {
        guard (scenePhase == .active || isCruising), !model.deviceSession.isBusy, !model.isStartingLocationSession,
              !model.isSwitchingMethod, let mode = model.activeFixedCoordinateMode,
              let point = JoystickStep.move(from: start, east: east, north: north, distance: metres) else { return nil }
        let target = LocationTarget(name: String(localized: "Joystick"), subtitle: "",
            latitude: point.latitude, longitude: point.longitude, coordinatesAreWGS84: mode == .wgs84)
        let coordinates = FixedCoordinateTransform.coordinates(for: target, mode: mode)
#if os(iOS) && !targetEnvironment(simulator)
        if model.locationMethod == .accessoryGPS {
            guard model.deviceSession.updateAccessoryRoute(to: target, coordinates: coordinates,
                arriving: false, onConfirmed: {}) else { return nil }
            return point
        }
#endif
        return model.deviceSession.updateLocation(target, simulationCoordinates: coordinates) == .updated ? point : nil
    }
}

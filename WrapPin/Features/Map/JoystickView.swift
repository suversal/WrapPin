import SwiftUI
import CoreLocation

struct JoystickView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded = false
    @State private var speed = 5.0
    @State private var showingSpeedControl = false
    @State private var cruiseVector: CGSize?
    @State private var lastHeadingVector = CGSize(width: 0, height: -40)
    @State private var liveCoordinate: CLLocationCoordinate2D?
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
        let speedText = speed < 20 ? String(format: "%.1f km/h", speed) : String(format: "%.0f km/h", speed)
        if speed <= 18 {
            let minutesPerKm = 60.0 / speed
            let mins = Int(minutesPerKm)
            let secs = Int(((minutesPerKm - Double(mins)) * 60).rounded()) % 60
            return String(format: "%@ · %d'%02d\"", speedText, mins, secs)
        }
        return speedText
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
                .highPriorityGesture(DragGesture(minimumDistance: 0).updating($vector) { value, state, _ in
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

                Button {
                    showingSpeedControl.toggle()
                } label: {
                    Text(verbatim: "\(speedSummary) ▾")
                        .font(.caption2.bold())
                        .monospacedDigit()
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showingSpeedControl, arrowEdge: .bottom) {
                    VStack(spacing: 10) {
                        HStack {
                            Text("Simulation speed")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(verbatim: speedSummary)
                                .font(.caption.bold())
                                .monospacedDigit()
                        }
                        Slider(value: $speed, in: 1...120)
                            .tint(.accentColor)
                        HStack(spacing: 6) {
                            ForEach([5.0, 10.0, 20.0, 60.0], id: \.self) { preset in
                                Button {
                                    speed = preset
                                } label: {
                                    Text(verbatim: "\(Int(preset))")
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 5)
                                        .background(
                                            abs(speed - preset) < 0.25 ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.08),
                                            in: Capsule()
                                        )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .padding(14)
                    .frame(width: 240)
                    .presentationCompactAdaptation(.popover)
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
        .onChange(of: expanded) { _, isExpanded in
            if !isExpanded {
                liveCoordinate = nil
                showingSpeedControl = false
            }
        }
        .onChange(of: model.deviceSession.phase) { _, phase in
            if case .active(let point) = phase {
                if expanded {
                    if map.selectedLocation?.id != point.id {
                        map.selectedLocation = point
                    }
                    if !isDragging { map.center(on: point) }
                }
            } else if case .idle = phase {
                cruiseVector = nil
                liveCoordinate = nil
            } else if case .stopping = phase {
                cruiseVector = nil
                liveCoordinate = nil
            } else if case .failed = phase {
                cruiseVector = nil
                liveCoordinate = nil
            }
        }
        .onChange(of: moving) { if !moving { halt() } }
        .onDisappear { cruiseVector = nil; liveCoordinate = nil; halt() }
        .task(id: moving) {
            guard moving, case .active(let start) = model.deviceSession.phase else { return }
            var cursor = liveCoordinate ?? start.coordinate
            while !Task.isCancelled && moving {
                let current = activeVector
                let length = hypot(current.width, current.height)
                guard length > 4 else { break }
                let throttle = isCruising && !isDragging ? 1.0 : min(1, length / 40)
                guard let next = step(from: cursor, fallbackTarget: start, east: current.width, north: -current.height,
                                      metres: speed / 3.6 * 0.5 * throttle) else { return }
                cursor = next
                liveCoordinate = next
                try? await Task.sleep(for: .milliseconds(500))
            }
        }
    }

    private func halt() {
#if os(iOS) && !targetEnvironment(simulator)
        model.deviceSession.accessorySession?.haltMovement()
#endif
    }

    private func nudge(_ east: Double, _ north: Double) {
        guard case .active(let start) = model.deviceSession.phase else { return }
        if let next = step(from: liveCoordinate ?? start.coordinate, fallbackTarget: start,
                           east: east, north: north, metres: speed / 3.6) {
            liveCoordinate = next
        }
    }

    private func step(from start: CLLocationCoordinate2D, fallbackTarget: LocationTarget, east: Double, north: Double,
                      metres: Double) -> CLLocationCoordinate2D? {
        guard (scenePhase == .active || isCruising), !model.deviceSession.isBusy, !model.isStartingLocationSession,
              !model.isSwitchingMethod,
              let point = JoystickStep.move(from: start, east: east, north: north, distance: metres) else { return nil }
        let mode = model.activeFixedCoordinateMode ?? model.coordinateMode(for: fallbackTarget)
        let target = LocationTarget(name: String(localized: "Joystick"), subtitle: "",
            latitude: point.latitude, longitude: point.longitude, coordinatesAreWGS84: mode == .wgs84)
        let coordinates = FixedCoordinateTransform.coordinates(for: target, mode: mode)
#if os(iOS) && !targetEnvironment(simulator)
        if model.locationMethod == .accessoryGPS {
            guard model.deviceSession.updateAccessoryRoute(to: target, coordinates: coordinates,
                arriving: false, onConfirmed: {
                    // Update selectedLocation synchronously in the same MainActor tick as phase = .active(target)
                    // so isShowingActiveTarget stays true without flickering the Stop & Restore button.
                    map.selectedLocation = target
                }) else { return nil }
            return point
        }
#endif
        guard model.deviceSession.updateLocation(target, simulationCoordinates: coordinates) == .updated else { return nil }
        map.selectedLocation = target
        return point
    }
}

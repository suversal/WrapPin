import CoreLocation
import Foundation
import SwiftUI
import UIKit

struct LocationSelectionCard: View {
    @Environment(\.isEmbeddedMapPanel) private var isEmbeddedMapPanel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Environment(AppModel.self) private var model
    let location: LocationTarget?
    let isFavourite: Bool
    let isResolvingAddress: Bool
    let isPaired: Bool
    let sessionPhase: DeviceSessionPhase
    let tunnelHandoffApp: TunnelHandoffApp
    let usesBuiltInTunnel: Bool
    let tunnelAppInstallURL: URL
    let previewingRouteMode: RouteMode?
    let routeError: String?
    let coordinateMode: FixedCoordinateMode
    let recommendedCoordinateMode: FixedCoordinateMode
    @Binding var isCollapsed: Bool
    let onCoordinateModeChange: (FixedCoordinateMode) -> Void
    let onToggleFavourite: () -> Void
    let onClearSelection: () -> Void
    let onPreviewRoute: (RouteMode) -> Void
    let onStart: () -> Void
    let onStop: () -> Void
    var realCoordinate: CLLocationCoordinate2D? = nil
    var onDockContentHeightChanged: ((CGFloat) -> Void)? = nil

    @State private var panelDrag: CGFloat = 0
    private var expansion: CGFloat { min(1, max(0, (isCollapsed ? 0 : 1) - panelDrag / 220)) }

    @State private var didCopyCoordinates = false
    @State private var isConfirmingStop = false
    @State private var isShowingAccessoryPreferences = false
    @State private var dockHeaderHeight: CGFloat = 0
    @State private var dockDetailsHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            if location != nil && !isEmbeddedMapPanel {
                MapPanelDisclosure(isCollapsed: $isCollapsed) { panelDrag = $0 }
            }
            if let location, let onDockContentHeightChanged {
                dockContent(for: location, onHeightChanged: onDockContentHeightChanged)
            } else {
                cardContent
                    .padding(.horizontal, 16)
                    .padding(.bottom, 16)
            }
        }
        .padding(.top, location == nil ? 16 : 0)
        .background {
            if !isEmbeddedMapPanel {
                Color.clear
                    .liquidGlassSurface(
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous),
                        prominentShadow: true
                    )
            }
        }
        .sensoryFeedback(.selection, trigger: isCollapsed)
        .confirmationDialog(
            "Stop the simulated location and restore your real location?",
            isPresented: $isConfirmingStop,
            titleVisibility: .visible
        ) {
            Button("Stop & Restore", role: .destructive, action: onStop)
            Button("Keep Simulated Location", role: .cancel) {}
        } message: {
            Text("WrapPin will end the simulated location and restore this iPhone's real location.")
        }
        .sheet(isPresented: $isShowingAccessoryPreferences) {
            NavigationStack {
                AccessoryPreferencesView()
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { isShowingAccessoryPreferences = false }
                        }
                    }
            }
            .environment(model)
        }
    }

    private func dockContent(
        for location: LocationTarget,
        onHeightChanged: @escaping (CGFloat) -> Void
    ) -> some View {
        VStack(spacing: 0) {
            locationHeader(for: location)
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 16)
                .padding(.bottom, 5)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockHeaderHeight = $0 }

            ScrollView {
                locationDetails
                    .padding(.horizontal, 16)
                    .padding(.top, 5)
                    .padding(.bottom, 12)
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { dockDetailsHeight = $0 }
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
            .accessibilityIdentifier("map.bottomCard")
        }
        .onChange(of: dockHeaderHeight + dockDetailsHeight, initial: true) { _, height in
            if height > 0 { onHeightChanged(height) }
        }
    }

    @ViewBuilder
    private var cardContent: some View {
        if let location {
            VStack(alignment: .leading, spacing: 16) {
                locationHeader(for: location)
                locationDetails
            }
        } else {
            HStack(spacing: 14) {
                Image(systemName: "hand.tap")
                    .font(.title2)
                    .foregroundStyle(.blue)

                VStack(alignment: .leading, spacing: 3) {
                    Text("Choose a location")
                        .font(.headline)
                    Text("Search for a place, or tap the map to choose one.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var locationDetails: some View {
        if model.needsLocationMethodChange {
            VStack(spacing: 10) {
                Text(LocationMethod.accessoryRestrictionMessage)
                    .font(.subheadline)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Switch to Developer Location") { model.setLocationMethod(.developer) }
                    .wrapPinPrimaryButton()
                    .disabled(!model.canChangeLocationMethod)
                Text("Requires pairing and a device tunnel. Switching will not start a session.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } else {
            availableLocationDetails
        }
    }

    private var availableLocationDetails: some View {
        VStack(alignment: .leading, spacing: onDockContentHeightChanged == nil ? 16 : 10) {
            if model.locationMethod == .accessoryGPS {
                if !isShowingActiveTarget, let distanceText = longDistanceWarningText {
                    longDistanceBanner(distanceText: distanceText)
                }
                primaryLocationButton
                if isFailure || sessionPhase == .stopping { statusDetails }
            }
            MapPanelDetails(progress: expansion) { coordinateModeSelection }
            if isShowingActiveTarget { ElevationReadout() }
            if model.locationMethod != .accessoryGPS { primaryLocationButton }

            if canPreviewRoute {
                MapPanelDetails(progress: expansion) {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 8) {
                            routePreviewButton(for: .walking)
                            routePreviewButton(for: .driving)
                        }
                    } else {
                        HStack(spacing: 8) {
                            routePreviewButton(for: .walking)
                            routePreviewButton(for: .driving)
                        }
                        .transition(detailTransition)
                    }
                }
            }

            if let routeError {
                Text(routeError)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if isActive && !isShowingActiveTarget {
                Button("Stop & Restore", role: .destructive) {
                    isConfirmingStop = true
                }
                .wrapPinSecondaryButton(tint: .red)
                .frame(maxWidth: .infinity)
            }

            if model.locationMethod != .accessoryGPS || (!isFailure && sessionPhase != .stopping) {
                statusDetails
            }

            if shouldOfferTunnelApp {
                Link(destination: tunnelAppInstallURL) {
                    Label(
                        String(
                            format: NSLocalizedString("Get %@", comment: ""),
                            tunnelHandoffApp.title),
                        systemImage: "arrow.up.right.square"
                    )
                    .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private var statusDetails: some View {
        MapPanelDetails(progress: isRoutineStatus ? expansion : 1) {
            VStack(spacing: 8) {
                Text(statusMessage)
                    .font(.caption)
                    .foregroundStyle(isFailure ? .red : .secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
    }

    private var primaryLocationButton: some View {
        Button(action: primaryAction) {
            HStack(spacing: 8) {
                if isWorking {
                    ProgressView().controlSize(.small).frame(width: 18, height: 18)
                } else {
                    Image(systemName: primarySymbol)
                        .font(.system(size: 17, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                }
                Text(primaryTitle)
                    .font(.body.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
        }
        .wrapPinPrimaryButton(tint: isShowingActiveTarget ? .red : .blue)
        .disabled(isPrimaryDisabled)
        .animation(
            reduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.82),
            value: primaryTitle
        )
        .accessibilityIdentifier("map.primaryLocationAction")
    }

    // Details fade and settle from slightly below while the card resizes around them.
    private var detailTransition: AnyTransition {
        reduceMotion
            ? .opacity
            : .opacity.combined(with: .offset(y: 10)).combined(
                with: .scale(scale: 0.97, anchor: .top))
    }

    private var coordinateModeBinding: Binding<FixedCoordinateMode> {
        Binding(
            get: { coordinateMode },
            set: { onCoordinateModeChange($0) }
        )
    }

    private var coordinateModeSelection: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("Simulation coordinate mode")
                .font(.subheadline.weight(.semibold))

            Picker("Simulation coordinate mode", selection: coordinateModeBinding) {
                Text("GCJ-02 correction").tag(FixedCoordinateMode.gcj02)
                Text("WGS84 unchanged").tag(FixedCoordinateMode.wgs84)
            }
            .pickerStyle(.segmented)
            .disabled(isWorking)

            Text(
                recommendedCoordinateMode == .gcj02
                    ? String(
                        localized:
                            "For mainland China, try GCJ-02 first. If the position is off, switch to WGS84."
                    )
                    : String(
                        localized:
                            "Outside mainland China, try WGS84 first. If the position is off, switch to GCJ-02."
                    )
            )
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if isShowingActiveTarget {
                Text("Switching modes updates the current simulated location immediately.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func routePreviewButton(for mode: RouteMode) -> some View {
        Button {
            onPreviewRoute(mode)
        } label: {
            HStack(spacing: 6) {
                if previewingRouteMode == mode {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: mode.symbol)
                }
                Text(
                    mode == .walking
                        ? String(localized: "Preview Walk") : String(localized: "Preview Drive")
                )
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
        }
        .wrapPinSecondaryButton()
        .disabled(isResolvingAddress || previewingRouteMode != nil)
    }

    @ViewBuilder
    private func locationHeader(for location: LocationTarget) -> some View {
        if dynamicTypeSize.isAccessibilitySize || isCollapsed {
            VStack(alignment: .leading, spacing: 6) {
                locationSummary(for: location)
                if !isCollapsed {
                    HStack(spacing: 4) {
                        Spacer()
                        locationActions
                    }
                }
            }
        } else {
            HStack(alignment: .top, spacing: 12) {
                locationSummary(for: location)
                Spacer(minLength: 0)
                locationActions
            }
        }
    }

    private func locationSummary(for location: LocationTarget) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "mappin.circle.fill")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.blue)
                .frame(width: 40, height: 40)
                .background(Color.blue.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 5) {
                Text(location.name)
                    .font(.headline)
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 3 : 2)

                if isCollapsed {
                    Text(compactPhaseTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(isActive ? .blue : .secondary)
                }

                if !isCollapsed {
                    HStack(spacing: 5) {
                        Text(locationDescription(for: location))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(dynamicTypeSize.isAccessibilitySize ? 4 : 1)

                        Button {
                            copyCoordinates(for: location)
                        } label: {
                            Image(systemName: didCopyCoordinates ? "checkmark.circle.fill" : "doc.on.doc")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(didCopyCoordinates ? .green : .blue)
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 24, height: 24)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(TactilePressButtonStyle())
                        .sensoryFeedback(.success, trigger: didCopyCoordinates)
                        .accessibilityLabel(didCopyCoordinates ? "Coordinates copied" : "Copy coordinates")
                    }

                    HStack(spacing: 6) {
                        if let altitude = displayedAltitude {
                            Label(
                                String(format: NSLocalizedString("Alt %.1fm", comment: ""), altitude),
                                systemImage: "mountain.2.fill"
                            )
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .monospacedDigit()
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.blue.opacity(0.12), in: Capsule())
                        }

                        Button {
                            copyCoordinates(for: location)
                        } label: {
                            Text(
                                String(
                                    format: "%.5f, %.5f",
                                    locale: Locale(identifier: "en_US_POSIX"),
                                    location.latitude,
                                    location.longitude
                                )
                            )
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                            .lineLimit(1)
                            .truncationMode(.tail)
                        }
                        .buttonStyle(.plain)

                        if let distanceBadgeText {
                            HStack(spacing: 3) {
                                if isLongDistanceFromReal {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                }
                                Text(distanceBadgeText)
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .lineLimit(1)
                            }
                            .foregroundStyle(isLongDistanceFromReal ? Color.orange : Color.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(
                                (isLongDistanceFromReal ? Color.orange.opacity(0.18) : Color.primary.opacity(0.07)),
                                in: Capsule()
                            )
                            .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func longDistanceBanner(distanceText: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "airplane.circle.fill")
                .font(.title3)
                .foregroundStyle(.orange)

            Text(
                String(
                    format: NSLocalizedString(
                        "%@ from your real location (>15 km). Consider a longer refresh countdown or anti-drift rules.",
                        comment: ""
                    ),
                    distanceText
                )
            )
            .font(.caption)
            .foregroundStyle(.primary)
            .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 4)

            Button("Anti-drift rules") {
                isShowingAccessoryPreferences = true
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.orange)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Color.orange.opacity(0.2), in: Capsule())
            .buttonStyle(.plain)
            .fixedSize(horizontal: true, vertical: false)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.orange.opacity(0.13), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    @ViewBuilder
    private var locationActions: some View {
        Button(action: onToggleFavourite) {
            Image(systemName: isFavourite ? "heart.fill" : "heart")
                .font(.title3)
                .foregroundStyle(isFavourite ? .pink : .secondary)
                .symbolEffect(.bounce, value: isFavourite)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(TactilePressButtonStyle())
        .sensoryFeedback(.impact(weight: .medium), trigger: isFavourite)
        .disabled(isResolvingAddress)
        .accessibilityLabel(isFavourite ? "Remove from favourites" : "Add to favourites")

        if canClearSelection {
            Button(action: onClearSelection) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(TactilePressButtonStyle())
            .accessibilityLabel("Clear selected location")
        }
    }

    private func locationDescription(for location: LocationTarget) -> String {
        let name = location.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let subtitle = location.subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subtitle.isEmpty else { return name }

        if subtitle.lowercased().hasPrefix(name.lowercased()) {
            let remainder = subtitle.dropFirst(name.count)
                .trimmingCharacters(in: CharacterSet(charactersIn: ", "))
            if !remainder.isEmpty {
                return remainder
            }
        }

        return subtitle
    }

    private func copyCoordinates(for location: LocationTarget) {
        UIPasteboard.general.string = String(
            format: "%.6f, %.6f",
            locale: Locale(identifier: "en_US_POSIX"),
            location.latitude,
            location.longitude
        )
        didCopyCoordinates = true

        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            didCopyCoordinates = false
        }
    }

    private var isActive: Bool {
        if case .active = sessionPhase { return true }
        return false
    }

    private var isShowingActiveTarget: Bool {
        guard
            let location,
            case .active(let activeTarget) = sessionPhase
        else { return false }
        return location.id == activeTarget.id
    }

    private var canHotRetargetSelectedLocation: Bool {
        guard let location,
              case .connecting = sessionPhase,
              model.locationMethod == .accessoryGPS,
              model.deviceSession.canRetargetAccessory
        else { return false }
        return model.deviceSession.pendingAccessoryTargetID != location.id
    }

    private var displayedAltitude: Double? {
        if model.locationMethod == .accessoryGPS, let fixed = model.fixedAltitude {
            return Double(fixed)
        }
        return model.terrain.metres
    }

    private var distanceFromRealMetres: Double? {
        guard let location, let realCoordinate else { return nil }
        return CLLocation(latitude: realCoordinate.latitude, longitude: realCoordinate.longitude)
            .distance(from: CLLocation(latitude: location.latitude, longitude: location.longitude))
    }

    private var isLongDistanceFromReal: Bool {
        (distanceFromRealMetres ?? 0) > 15_000
    }

    private var longDistanceWarningText: String? {
        guard let metres = distanceFromRealMetres, metres > 15_000 else { return nil }
        return Self.formatDistance(metres)
    }

    private var distanceFromReferenceMetres: Double? {
        guard let location else { return nil }
        if let real = distanceFromRealMetres { return real }
        if case .active(let activeTarget) = sessionPhase, activeTarget.id != location.id {
            return CLLocation(latitude: activeTarget.latitude, longitude: activeTarget.longitude)
                .distance(from: CLLocation(latitude: location.latitude, longitude: location.longitude))
        }
        return nil
    }

    private var distanceBadgeText: String? {
        guard let metres = distanceFromReferenceMetres, metres >= 10 else { return nil }
        return Self.formatDistance(metres)
    }

    private static func formatDistance(_ metres: Double) -> String {
        if metres >= 1000 {
            let km = metres / 1000
            if km >= 1000 {
                return String(format: "%.0f km", locale: Locale(identifier: "en_US_POSIX"), km)
            }
            if km >= 100 {
                return String(format: "%.1f km", locale: Locale(identifier: "en_US_POSIX"), km)
            }
            return String(format: "%.2f km", locale: Locale(identifier: "en_US_POSIX"), km)
        }
        return "\(Int(metres.rounded())) m"
    }

    private var isWorking: Bool {
        if canHotRetargetSelectedLocation { return false }
        switch sessionPhase {
        case .openingLocalDevVPN, .discovering, .connecting, .stopping:
            return true
        case .idle, .active, .failed:
            return false
        }
    }

    private var isFailure: Bool {
        if case .failed = sessionPhase { return true }
        return false
    }

    private var compactPhaseTitle: String {
        if model.needsLocationMethodChange { return String(localized: "Accessory GPS unavailable") }
        if canHotRetargetSelectedLocation || (isActive && !isShowingActiveTarget) {
            return String(localized: "Location preview")
        }
        return switch sessionPhase {
        case .active: String(localized: "Location session active")
        case .stopping: String(localized: "Restoring real location")
        case .openingLocalDevVPN, .discovering, .connecting: String(localized: "Connecting…")
        case .failed: String(localized: "Connection failed")
        case .idle: isPaired ? String(localized: "Ready") : String(localized: "Pair this device")
        }
    }

    // Status copy that only repeats what the buttons already say; hidden while collapsed.
    private var isRoutineStatus: Bool {
        switch sessionPhase {
        case .idle:
            isPaired
        case .active:
            isShowingActiveTarget
        case .openingLocalDevVPN, .discovering, .connecting, .stopping, .failed:
            false
        }
    }

    private var shouldOfferTunnelApp: Bool {
        guard case .failed(let message) = sessionPhase else { return false }
        return message
            == String(
                localized:
                    "Could not open the selected tunnel app. Check that it is installed and supports app links."
            )
    }

    private var primaryTitle: String {
        switch sessionPhase {
        case .openingLocalDevVPN:
            usesBuiltInTunnel
                ? String(localized: "Starting built-in tunnel…")
                : String(
                    format: NSLocalizedString("Opening %@…", comment: ""), tunnelHandoffApp.title)
        case .discovering:
            String(localized: "Finding This iPhone…")
        case .connecting:
            if canHotRetargetSelectedLocation {
                String(localized: "Update Location")
            } else {
                model.deviceSession.isWaitingForAccessoryLocation ? String(localized: "Verifying location") : String(localized: "Starting Location…")
            }
        case .active:
            isShowingActiveTarget
                ? String(localized: "Stop & Restore")
                : String(localized: "Update Location")
        case .stopping:
            String(localized: "Restoring Real Location…")
        case .failed:
            String(localized: "Try Again")
        case .idle:
            String(localized: "Start Location")
        }
    }

    private var primarySymbol: String {
        switch sessionPhase {
        case .active: isShowingActiveTarget ? "stop.circle.fill" : "location.fill"
        case .failed: "arrow.clockwise"
        case .idle: "location.fill"
        case .openingLocalDevVPN, .discovering, .connecting, .stopping:
            canHotRetargetSelectedLocation ? "location.fill" : "hourglass"
        }
    }

    private var isPrimaryDisabled: Bool {
        // A map pin already has coordinates. Its address is optional for Accessory GPS.
        (isResolvingAddress && model.locationMethod != .accessoryGPS) || isWorking || (!isPaired && !isActive)
    }

    private var canClearSelection: Bool {
        switch sessionPhase {
        case .idle, .failed:
            true
        case .active:
            !isShowingActiveTarget
        case .openingLocalDevVPN, .discovering, .connecting, .stopping:
            canHotRetargetSelectedLocation
        }
    }

    private var canPreviewRoute: Bool {
        switch sessionPhase {
        case .idle, .active:
            true
        case .openingLocalDevVPN, .discovering, .connecting, .stopping, .failed:
            false
        }
    }

    private var statusMessage: String {
        switch sessionPhase {
        case .idle:
            return isPaired
                ? String(localized: "Start when ready. Stop restores this iPhone's real location.")
                : String(localized: "Pair this iPhone before starting location control.")
        case .openingLocalDevVPN:
            if usesBuiltInTunnel {
                return String(localized: "WrapPin is connecting its built-in device tunnel.")
            }
            return tunnelHandoffApp == .localDevVPN
                ? String(
                    localized:
                        "Wait for LocalDevVPN to connect and return. If it does not, return to WrapPin yourself."
                )
                : String(
                    localized: "Turn on the tunnel in the selected app, then return to WrapPin.")
        case .discovering:
            return String(localized: "Finding the paired iPhone through the private local tunnel.")
        case .connecting:
            if canHotRetargetSelectedLocation { return String(localized: "Tap Update Location to use this point.") }
            if model.deviceSession.isWaitingForAccessoryLocation {
#if os(iOS) && !targetEnvironment(simulator)
                if let headline = model.deviceSession.accessorySession?.stageHeadline {
                    return headline
                }
#endif
                return String(localized: "Waiting for iOS to confirm the selected point.")
            }
            return String(localized: "Opening the secure location session.")
        case .active(let target):
            if !isShowingActiveTarget, let location {
                return String(
                    format: NSLocalizedString(
                        "Currently using %@. Update to move to %@.", comment: ""),
                    target.name,
                    location.name
                )
            }
            return String(
                format: NSLocalizedString(
                    "This iPhone is using %@. Stop & Restore ends the simulation and restores its real location.",
                    comment: ""
                ),
                target.name
            )
        case .stopping:
#if os(iOS) && !targetEnvironment(simulator)
            if model.deviceSession.accessorySession?.lastTimeoutIssue != nil {
                return String(localized: "Location confirmation timed out. Checking your real location…")
            }
#endif
            return String(
                localized:
                    "Restoring this iPhone's real location. Keep WrapPin open until this finishes.")
        case .failed(let message):
            return message
        }
    }

    private func primaryAction() {
        if isShowingActiveTarget {
            isConfirmingStop = true
        } else {
            onStart()
        }
    }
}

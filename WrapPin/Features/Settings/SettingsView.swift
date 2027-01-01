import CoreLocation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SettingsView: View {
    private static let repositoryURL = URL(
        string: "https://github.com/suversal/WrapPin"
    )!
    private static let bugReportURL = URL(
        string: "https://github.com/suversal/WrapPin/issues/new?template=bug_report.yml"
    )!
    private static let featureRequestURL = URL(
        string: "https://github.com/suversal/WrapPin/issues/new?template=feature_request.yml"
    )!
    private static let xProfileURL = URL(
        string: "https://x.com/suversal"
    )!

    @Environment(AppModel.self) private var appModel
    @Environment(ReleaseUpdateModel.self) private var releaseUpdates
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .body) private var xLogoSize: CGFloat = 25
    @State private var isShowingDeviceSetup = false
    @State private var isReplayingOnboarding = false
    @State private var confirmingSwitch = false
    @State private var isConfirmingReset = false
    @State private var resetError: String?
    @State private var isImportingAccessoryCredentials = false
    @State private var isConfirmingAccessoryCredentialRemoval = false
    @State private var accessoryCredentialError: String?
    @State private var isExportingLibraryBackup = false
    @State private var isImportingLibraryBackup = false
    @State private var libraryBackupDocument: LibraryBackupDocument?
    @State private var libraryBackupMessage: String?
    @State private var libraryBackupIsError = false
#if WRAPPIN_TUNNEL_EDITION
    @StateObject private var builtInTunnel = BuiltInTunnelManager.shared
#endif

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    VStack(alignment: .leading, spacing: 10) {
                        settingsRowLabel("Theme", symbol: "paintpalette")
                            .font(.subheadline.weight(.medium))

                        themePicker
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading, spacing: 10) {
                        settingsRowLabel("Map Style", symbol: "map")
                            .font(.subheadline.weight(.medium))

                        mapStylePicker
                    }
                    .padding(.vertical, 4)
                }

                if LocationMethod.accessoryRestricted {
                    Section {
                        LabeledContent("Location Method", value: appModel.locationMethod.title)
                        Label(LocationMethod.accessoryRestrictionMessage, systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if appModel.needsLocationMethodChange {
                            Button("Switch to Developer Location") { appModel.setLocationMethod(.developer) }
                                .disabled(!appModel.canChangeLocationMethod)
                        }
                        if appModel.hasAccessoryGPSCredentials {
                            Button("Remove MFi Credentials", role: .destructive) {
                                isConfirmingAccessoryCredentialRemoval = true
                            }
                            .disabled(!appModel.canChangeLocationMethod)
                        }
                    }
                } else if LocationMethod.supportsAccessoryGPS {
                    locationMethodSection
                    if appModel.locationMethod == .accessoryGPS {
                        Section {
                            NavigationLink {
                                AccessoryPreferencesView()
                            } label: {
                                settingsRowLabel("Location refresh and network rules", symbol: "arrow.triangle.2.circlepath")
                            }
                        }
                    }
                }

                Section {
                    Toggle("Live Activity", isOn: Bindable(appModel).liveEnabled)
                } footer: {
                    Text("Show status and route progress on the Lock Screen and Dynamic Island. No addresses or coordinates are shown.")
                }

                Section {
                    if appModel.locationMethod == .accessoryGPS && LocationMethod.supportsAccessoryGPS {
                        Toggle("Use fixed altitude", isOn: Binding(
                            get: { appModel.fixedAltitude != nil },
                            set: { appModel.fixedAltitude = $0 ? Int((appModel.terrain.metres ?? 0).rounded()) : nil }
                        ))
                        if appModel.fixedAltitude != nil {
                            let height = Binding<Int>(
                                get: { appModel.fixedAltitude ?? 0 },
                                set: { appModel.fixedAltitude = min(9000, max(-500, $0)) }
                            )
                            HStack {
                                Text("Altitude (m)")
                                TextField("Altitude (m)", value: height, format: .number.grouping(.never))
                                    .multilineTextAlignment(.trailing).monospacedDigit()
                                    .keyboardType(.numbersAndPunctuation)
                                Stepper("Altitude (m)", value: height, in: -500...9000).labelsHidden()
                            }
                            Text("Fixed altitude applies to all points and routes. Automatic lookups are paused.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Automatic terrain elevation", isOn: Bindable(appModel).terrainEnabled)
                        .disabled(appModel.fixedAltitude != nil && appModel.locationMethod == .accessoryGPS)
                    if appModel.terrainEnabled && (appModel.fixedAltitude == nil || appModel.locationMethod != .accessoryGPS) {
                        if let altitude = appModel.terrain.metres {
                            LabeledContent("Terrain elevation", value: "\(Int(altitude.rounded())) m")
                        } else if appModel.terrain.unavailable {
                            Text("Elevation unavailable. Using the original altitude.")
                        }
                    }
                } footer: {
                    VStack(alignment: .leading) {
                        Text("When enabled, WrapPin sends the target or up to 24 route samples to Open-Meteo. Only Accessory GPS transmits the estimated ground elevation.")
                        Link("Open-Meteo · Copernicus DEM", destination: URL(string: "https://open-meteo.com/en/docs/elevation-api")!)
                    }
                }

                Section("Device") {
                    NavigationLink {
                        ConnectionHealthView()
                            .environment(appModel)
                    } label: {
                        settingsRowLabel("Connection Health", symbol: "stethoscope")
                    }

                    Button {
                        isShowingDeviceSetup = true
                    } label: {
                        Label {
                            pairingConnectionLabel
                        } icon: {
                            settingsRowIcon("iphone.and.arrow.forward")
                        }
                    }
                    .foregroundStyle(.primary)

#if WRAPPIN_TUNNEL_EDITION
                    NavigationLink {
                        BuiltInTunnelSettingsView()
                            .environment(appModel)
                    } label: {
                        HStack {
                            settingsRowLabel("Built-in Tunnel", symbol: "network")
                            Spacer()
                            Text(builtInTunnelStatus)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .task { await builtInTunnel.refresh() }
#endif
                }

                if appModel.locationMethod == .developer && !appModel.usesBuiltInTunnel {
                    Section {
                        Picker(selection: tunnelHandoffAppBinding) {
                            ForEach(TunnelHandoffApp.allCases) { app in
                                Text(app.title).tag(app)
                            }
                        } label: {
                            settingsRowLabel("Tunnel App", symbol: "network")
                        }
                        .accessibilityHint("Selects the app to open when WrapPin cannot reach the paired iPhone.")
                    } footer: {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("This setting chooses which app WrapPin opens for tunnel setup; it does not limit which apps are compatible. Other VPN or proxy apps can also be used if they provide a correctly configured device tunnel. Enable their tunnel manually first.")

                            switch appModel.tunnelHandoffApp {
                            case .localDevVPN:
                                Text("On Wi-Fi, WrapPin opens LocalDevVPN if the paired iPhone is unreachable. On mobile data, it uses LocalDevVPN's connect-and-return flow before continuing. If it does not return automatically, check its tunnel and come back to WrapPin.")
                            case .shadowrocket:
                                Text("WrapPin asks Shadowrocket to connect its VPN only when it cannot find the paired iPhone's device connection. Shadowrocket requires Include Route 10.7.0.1/32 turned on in its Settings. If mobile data fails, use Wi-Fi. WrapPin cannot inspect Shadowrocket's VPN switch.")
                            case .surge:
                                Text("WrapPin asks Surge to start its selected configuration only when it cannot find the paired iPhone's device connection. Surge 5.23+ requires 10.7.0.1/32 in tun-included-routes and 10.7.0.1 = reflect in IP Rewrite. If mobile data fails, use Wi-Fi. WrapPin cannot inspect Surge's VPN switch.")
                            case .loon:
                                Text("WrapPin asks Loon to turn on its VPN only when it cannot find the paired iPhone's device connection. Loon build 1007+ requires include-tun = 10.7.0.1/32 and an enabled plugin with 10.7.0.1 = reflect in IP Rewrite. If mobile data fails, use Wi-Fi. WrapPin cannot inspect Loon's VPN switch.")
                            case .stash, .egern:
                                Text(String(
                                    format: NSLocalizedString(
                                        "WrapPin asks %@ to turn on its VPN only when it cannot find the paired iPhone's device connection. Its configuration must send connections to 10.7.0.1 back to this iPhone; check the result in Connection Health. If mobile data fails, use Wi-Fi. WrapPin cannot inspect its VPN switch.",
                                        comment: ""
                                    ),
                                    appModel.tunnelHandoffApp.title
                                ))
                            case .quantumultX:
                                Text("WrapPin opens Quantumult X when it cannot find the paired iPhone's device connection. Quantumult X has no link that turns on its VPN, so turn it on yourself and return to WrapPin. Its configuration must send connections to 10.7.0.1 back to this iPhone; check the result in Connection Health. If mobile data fails, use Wi-Fi.")
                            case .singBox:
                                Text("WrapPin opens sing-box when it cannot find the paired iPhone's device connection. sing-box has no link that turns on its VPN, so turn it on yourself and return to WrapPin. sing-box 1.12+ requires loopback_address set to 10.7.0.1 in its TUN inbound. If mobile data fails, use Wi-Fi.")
                            }
                        }
                    }
                }

                Section {
                    NavigationLink {
                        ShortcutsGuideView()
                    } label: {
                        settingsRowLabel("Shortcuts", symbol: "square.2.layers.3d")
                    }
                }

                Section {
                    Button {
                        do {
                            let data = try appModel.exportLibraryBackupData()
                            libraryBackupDocument = LibraryBackupDocument(data: data)
                            libraryBackupMessage = nil
                            libraryBackupIsError = false
                            isExportingLibraryBackup = true
                        } catch {
                            libraryBackupMessage = error.localizedDescription
                            libraryBackupIsError = true
                        }
                    } label: {
                        settingsRowLabel("Export Places & Routes (JSON)", symbol: "square.and.arrow.up")
                    }
                    .foregroundStyle(.primary)
                    .disabled(appModel.favouriteLocations.isEmpty && appModel.favouriteCustomRoutes.isEmpty)

                    Button {
                        libraryBackupMessage = nil
                        libraryBackupIsError = false
                        isImportingLibraryBackup = true
                    } label: {
                        settingsRowLabel("Import Places & Routes (JSON)", symbol: "square.and.arrow.down")
                    }
                    .foregroundStyle(.primary)

                    if let libraryBackupMessage {
                        Text(libraryBackupMessage)
                            .font(.caption)
                            .foregroundStyle(libraryBackupIsError ? .red : .green)
                    }
                } header: {
                    Text("Backup & Restore")
                } footer: {
                    Text("Exports saved places and custom routes as JSON and merges imports without duplicates. Credentials, pairing records, and history are never included.")
                }
                .fileExporter(
                    isPresented: $isExportingLibraryBackup,
                    document: libraryBackupDocument,
                    contentType: .json,
                    defaultFilename: "WrapPin-Backup.json"
                ) { result in
                    switch result {
                    case .success:
                        libraryBackupMessage = String(localized: "Backup exported.")
                        libraryBackupIsError = false
                    case .failure(let error):
                        libraryBackupMessage = error.localizedDescription
                        libraryBackupIsError = true
                    }
                }
                .fileImporter(
                    isPresented: $isImportingLibraryBackup,
                    allowedContentTypes: [.json],
                    allowsMultipleSelection: false
                ) { result in
                    switch result {
                    case .success(let urls):
                        guard let url = urls.first else { return }
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        do {
                            let data = try Data(contentsOf: url)
                            let summary = try appModel.importLibraryBackup(data)
                            libraryBackupMessage = String(
                                format: NSLocalizedString("Imported %lld places and %lld routes (skipped %lld duplicates).", comment: ""),
                                summary.addedPlaces,
                                summary.addedRoutes,
                                summary.skippedPlaces + summary.skippedRoutes
                            )
                            libraryBackupIsError = false
                        } catch {
                            libraryBackupMessage = error.localizedDescription
                            libraryBackupIsError = true
                        }
                    case .failure(let error):
                        libraryBackupMessage = error.localizedDescription
                        libraryBackupIsError = true
                    }
                }

                if appModel.locationMethod == .developer {
                    backgroundIndicatorSection
                } else {
                    Section("Location Authorization") {
                        Button {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        } label: {
                            settingsRowLabel("Open iOS Settings", symbol: "gear")
                        }
                        Text("Accessory GPS needs Precise Location. Keep location access enabled while the session runs in the background.")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Toggle(isOn: anonymousUsageStatisticsBinding) {
                        settingsRowLabel("Share Anonymous Usage Statistics", symbol: "chart.bar")
                    }

                    NavigationLink {
                        UsageStatisticsPrivacyView()
                    } label: {
                        settingsRowLabel("What Is Shared", symbol: "hand.raised")
                    }
                } header: {
                    Text("Privacy")
                } footer: {
                    Text("Optional and off by default. Helps estimate activity from participating installations. Locations, searches and pairing data are never included.")
                }

                Section {
                    NavigationLink {
                        AboutWrapPinView()
                    } label: {
                        settingsRowLabel("About WrapPin", symbol: "info.circle")
                    }

                    LabeledContent {
                        Text(versionText)
                    } label: {
                        settingsRowLabel("Version", symbol: "tag")
                    }
                    LabeledContent {
                        Text(buildNumberText)
                    } label: {
                        settingsRowLabel("Build", symbol: "hammer")
                    }
                    LabeledContent {
                        Text(buildDateText)
                    } label: {
                        settingsRowLabel("Built", symbol: "calendar")
                    }

                    Button {
                        isReplayingOnboarding = true
                    } label: {
                        settingsRowLabel("Replay Introduction", symbol: "sparkles")
                    }
                    .foregroundStyle(.primary)
                } header: {
                    Text("About")
                } footer: {
                    Text("WrapPin is based on earlier [Roam Control](https://github.com/seanhowarthdev/Roam-Control) source releases by Sean Howarth. Thank you for sharing the original project.")
                }

                Section {
                    Button {
                        Task { await releaseUpdates.checkForUpdates() }
                    } label: {
                        Label {
                            Text(updateCheckTitle)
                        } icon: {
                            settingsRowIcon(updateCheckSymbol)
                        }
                    }
                    .disabled(releaseUpdates.status == .checking)

                    updateStatusDetail
                } header: {
                    Text("Updates")
                } footer: {
                    Text("WrapPin checks the latest public GitHub release when it opens. You can check again here. Location, pairing and diagnostic data are not sent with this request.")
                }

                Section {
                    Link(destination: Self.repositoryURL) {
                        settingsRowLabel("View & Star on GitHub", symbol: "star")
                    }

                    Link(destination: Self.bugReportURL) {
                        settingsRowLabel("Report a Bug", symbol: "ladybug")
                    }

                    Link(destination: Self.featureRequestURL) {
                        settingsRowLabel("Request a Feature", symbol: "lightbulb")
                    }

                    Link(destination: Self.xProfileURL) {
                        Label {
                            Text("Follow Me")
                        } icon: {
                            Text(verbatim: "𝕏")
                                .font(.system(size: xLogoSize, weight: .regular))
                                .frame(width: 24, height: xLogoSize)
                                .accessibilityHidden(true)
                        }
                    }
                } header: {
                    Text("Community")
                } footer: {
                    Text("Star the repository if WrapPin helps you, or suggest an improvement. For pairing or connection problems, open Connection Health and use Copy Diagnostics. Never include pairing records, credentials or private locations.")
                }

                Section {
                    Button(role: .destructive) {
                        isConfirmingReset = true
                    } label: {
                        settingsRowLabel("Reset WrapPin", symbol: "arrow.counterclockwise")
                    }
                } footer: {
                    Text("This clears the pairing record and local app settings, then shows onboarding again. VPN configurations remain in iOS Settings.")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(preferredColorScheme)
        .fileImporter(isPresented: $isImportingAccessoryCredentials,
                      allowedContentTypes: [.data], allowsMultipleSelection: true,
                      onCompletion: importAccessoryCredentials)
        .confirmationDialog("Remove MFi credentials?", isPresented: $isConfirmingAccessoryCredentialRemoval) {
            Button("Remove MFi Credentials", role: .destructive) {
                do { try appModel.removeAccessoryGPSCredentials() }
                catch { accessoryCredentialError = error.localizedDescription }
            }
        }
        .sheet(isPresented: $isShowingDeviceSetup) {
            PairingSetupView()
                .environment(appModel)
        }
        .fullScreenCover(isPresented: $isReplayingOnboarding) {
            OnboardingView(isReplay: true)
                .environment(appModel)
        }
        .confirmationDialog(
            "Reset WrapPin?",
            isPresented: $isConfirmingReset,
            titleVisibility: .visible
        ) {
            Button("Reset App", role: .destructive) {
                Task { await resetApp() }
            }
        } message: {
            Text("Your pairing record and local choices will be removed. You will return to the welcome screen.")
        }
        .alert("Reset could not finish", isPresented: isShowingResetError) {
            Button("OK", role: .cancel) {
                resetError = nil
            }
        } message: {
            Text(resetError ?? String(localized: "Please try again."))
        }
    }

    private var locationMethodSection: some View {
        Section {
            Picker(selection: Binding(get: { appModel.locationMethod }, set: appModel.setLocationMethod)) {
                ForEach(LocationMethod.allCases, id: \.self) { method in
                    Text(method.title).tag(method)
                }
            } label: {
                settingsRowLabel("Location Method", symbol: "location.viewfinder")
            }
            .disabled(!appModel.canChangeLocationMethod)

            if appModel.isSwitchingMethod {
                ProgressView("Switching location method…")
            } else if case .active = appModel.deviceSession.phase {
                Button {
                    confirmingSwitch = true
                } label: {
                    Label(String(format: NSLocalizedString("Switch to %@", comment: ""), appModel.alternateMethod.title),
                          systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(!appModel.canSwitchSession)
                .confirmationDialog("Switch location method?", isPresented: $confirmingSwitch, titleVisibility: .visible) {
                    Button("Stop and switch") { Task { await appModel.switchActiveMethod() } }
                } message: {
                    Text("The old session will stop first. The new method will start at the last confirmed point. Your real location may be visible briefly.")
                }
                if !appModel.isReady(for: appModel.alternateMethod) {
                    Text("Set up both pairing and MFi credentials before switching during a session.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            if let error = appModel.switchError { Text(error).foregroundStyle(.red) }

            if appModel.locationMethod == .accessoryGPS {
                LabeledContent {
                    Text(appModel.hasAccessoryGPSCredentials ? String(localized: "Saved on this device") : String(localized: "Not configured"))
                } label: {
                    Text("MFi Credentials")
                }
                Button("Import MFi Credentials") { isImportingAccessoryCredentials = true }
                    .disabled(!appModel.canChangeLocationMethod)
                if appModel.hasAccessoryGPSCredentials {
                    Button("Remove MFi Credentials", role: .destructive) {
                        isConfirmingAccessoryCredentialRemoval = true
                    }
                    .disabled(!appModel.canChangeLocationMethod)
                }
                if let accessoryCredentialError {
                    Text(accessoryCredentialError)
                        .foregroundStyle(.red)
                }
            }
        } footer: {
            if appModel.locationMethod == .accessoryGPS {
                Text("Select the MFi certificate (.p7b) and signing key (.pk8) together from Files.")
            }
        }
    }

    private func importAccessoryCredentials(_ result: Result<[URL], Error>) {
        accessoryCredentialError = nil
        do {
            let files = try result.get()
            guard files.count == 2,
                  let certificate = files.first(where: { $0.pathExtension.lowercased() == "p7b" }),
                  let key = files.first(where: { $0.pathExtension.lowercased() == "pk8" }) else {
                accessoryCredentialError = String(localized: "Select the MFi certificate (.p7b) and signing key (.pk8) together from Files.")
                return
            }
            let certificateAccess = certificate.startAccessingSecurityScopedResource()
            let keyAccess = key.startAccessingSecurityScopedResource()
            defer {
                if certificateAccess { certificate.stopAccessingSecurityScopedResource() }
                if keyAccess { key.stopAccessingSecurityScopedResource() }
            }
            try appModel.importAccessoryGPSCredentials(certificate: certificate, privateKey: key)
        } catch {
            accessoryCredentialError = error.localizedDescription
        }
    }

    private var connectionLabel: String {
        switch appModel.connectionState {
        case .notConfigured: String(localized: "Not paired")
        case .ready: String(localized: "Ready")
        case .connecting: String(localized: "Connecting")
        case .active: String(localized: "Active")
        case .failed: String(localized: "Problem")
        }
    }

    private func settingsRowLabel(_ title: LocalizedStringKey, symbol: String) -> some View {
        Label {
            Text(title)
        } icon: {
            settingsRowIcon(symbol)
        }
    }

    private func settingsRowIcon(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.body)
            .frame(width: 24)
            .accessibilityHidden(true)
    }

    private var preferredColorScheme: ColorScheme? {
        switch appModel.appearance {
        case .automatic: nil
        case .light: .light
        case .dark: .dark
        }
    }

    private var appearanceBinding: Binding<AppAppearance> {
        Binding(
            get: { appModel.appearance },
            set: appModel.setAppearance
        )
    }

    @ViewBuilder
    private var themePicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Theme", selection: appearanceBinding) {
                ForEach(AppAppearance.allCases) { appearance in
                    Label(appearance.title, systemImage: appearance.systemImage)
                        .tag(appearance)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Theme", selection: appearanceBinding) {
                ForEach(AppAppearance.allCases) { appearance in
                    Label(appearance.title, systemImage: appearance.systemImage)
                        .tag(appearance)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var mapStylePicker: some View {
        if dynamicTypeSize.isAccessibilitySize {
            Picker("Map Style", selection: mapStyleBinding) {
                ForEach(MapDisplayStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.menu)
        } else {
            Picker("Map Style", selection: mapStyleBinding) {
                ForEach(MapDisplayStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
    }

    @ViewBuilder
    private var pairingConnectionLabel: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 3) {
                Text("Pairing & Connection")
                Text(connectionLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                Text("Pairing & Connection")
                Spacer()
                Text(connectionLabel)
                    .foregroundStyle(.secondary)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var mapStyleBinding: Binding<MapDisplayStyle> {
        Binding(
            get: { appModel.mapDisplayStyle },
            set: appModel.setMapDisplayStyle
        )
    }

    private var tunnelHandoffAppBinding: Binding<TunnelHandoffApp> {
        Binding(
            get: { appModel.tunnelHandoffApp },
            set: appModel.setTunnelHandoffApp
        )
    }

#if WRAPPIN_TUNNEL_EDITION
    private var builtInTunnelStatus: String {
        if builtInTunnel.isStarting { return String(localized: "Connecting") }
        if builtInTunnel.hasConfiguration && !builtInTunnel.isConfigurationEnabled {
            return String(localized: "VPN Configuration Disabled")
        }
        switch builtInTunnel.status {
        case .connected: return String(localized: "Connected")
        case .connecting, .reasserting: return String(localized: "Connecting")
        case .disconnecting: return String(localized: "Disconnecting")
        case .disconnected, .invalid: return String(localized: "Disconnected")
        @unknown default: return String(localized: "Unknown")
        }
    }
#endif

    private var anonymousUsageStatisticsBinding: Binding<Bool> {
        Binding(
            get: { appModel.sharesAnonymousUsageStatistics },
            set: appModel.setSharesAnonymousUsageStatistics
        )
    }

    private var backgroundIndicatorSection: some View {
        Section {
            Toggle(isOn: Binding(
                get: { appModel.reducesBackgroundLocationIndicator },
                set: appModel.setReducesBackgroundLocationIndicator
            )) {
                settingsRowLabel("Reduce Background Location Indicator", symbol: "location")
            }

            LabeledContent {
                Text(appModel.deviceSession.backgroundKeepAlive.authorizationTitle)
            } label: {
                settingsRowLabel("Location Authorization", symbol: "location.circle")
            }

            if appModel.reducesBackgroundLocationIndicator,
               appModel.deviceSession.backgroundKeepAlive.authorizationStatus != .authorizedAlways {
                Text("Always access has not been granted. If the upgrade prompt does not appear or you previously declined it, open iOS Settings and choose Always. The indicator remains visible until access is granted.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if appModel.reducesBackgroundLocationIndicator
                || appModel.deviceSession.backgroundKeepAlive.authorizationStatus == .authorizedAlways {
                Button {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        openURL(url)
                    }
                } label: {
                    settingsRowLabel("Open iOS Settings", symbol: "gear")
                }
            }
        } header: {
            Text("Background Location Indicator")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text("Optional and off by default. Enabling requires Always location access to hide the blue location indicator while keeping a simulation active in the background. iOS may periodically remind you that WrapPin uses location in the background. Coordinates received for background keep-alive are never saved or uploaded.")
                Text("Turning this off restores the indicator but cannot revoke Always access. You can change access back to While Using the App in iOS Settings.")
            }
        }
    }

    private var versionText: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        return version ?? "1.0"
    }

    private var buildNumberText: String {
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        return build ?? "Unknown"
    }

    private var buildDateText: String {
        if
            let timestamp = Bundle.main.object(
                forInfoDictionaryKey: "WrapPinBuildTimestamp"
            ) as? String,
            let buildDate = ISO8601DateFormatter().date(from: timestamp)
        {
            return buildDate.formatted(date: .abbreviated, time: .shortened)
        }

        guard
            let executableURL = Bundle.main.executableURL,
            let values = try? executableURL.resourceValues(forKeys: [.contentModificationDateKey]),
            let buildDate = values.contentModificationDate
        else { return String(localized: "Unknown") }

        return buildDate.formatted(date: .abbreviated, time: .shortened)
    }

    private var updateCheckTitle: String {
        switch releaseUpdates.status {
        case .checking: String(localized: "Checking for Updates…")
        default: String(localized: "Check for Updates")
        }
    }

    private var updateCheckSymbol: String {
        releaseUpdates.status == .checking ? "arrow.triangle.2.circlepath" : "arrow.down.circle"
    }

    @ViewBuilder
    private var updateStatusDetail: some View {
        switch releaseUpdates.status {
        case .idle, .checking:
            EmptyView()
        case .updateAvailable(let release):
            Link(destination: release.releaseURL) {
                Label(
                    String(
                        format: NSLocalizedString("View release %@", comment: ""),
                        release.version
                    ),
                    systemImage: "arrow.up.right.square"
                )
            }
            Text(
                String(
                    format: NSLocalizedString("A newer public release is available: %@.", comment: ""),
                    release.name
                )
            )
                .font(.caption)
                .foregroundStyle(.secondary)
        case .current(let release):
            Label(
                String(
                    format: NSLocalizedString("You have the latest public release (%@).", comment: ""),
                    release.version
                ),
                systemImage: "checkmark.circle"
            )
                .font(.subheadline)
                .foregroundStyle(.green)
        case .newerLocalBuild(let release):
            Link(destination: release.releaseURL) {
                Label(
                    String(
                        format: NSLocalizedString("View public release %@", comment: ""),
                        release.version
                    ),
                    systemImage: "arrow.up.right.square"
                )
            }
            Text(
                String(
                    format: NSLocalizedString("You are using a newer local test build (%@ Build %@).", comment: ""),
                    versionText,
                    buildNumberText
                )
            )
                .font(.caption)
                .foregroundStyle(.secondary)
        case .noPublishedRelease:
            Label("No public GitHub release has been published yet.", systemImage: "clock")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        case .unavailable:
            Label("Couldn’t check GitHub right now. Try again later.", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var isShowingResetError: Binding<Bool> {
        Binding(
            get: { resetError != nil },
            set: { if !$0 { resetError = nil } }
        )
    }

    @MainActor
    private func resetApp() async {
        do {
            try await appModel.resetApp()
            dismiss()
        } catch {
            resetError = error.localizedDescription
        }
    }
}

private struct LibraryBackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

#Preview {
    SettingsView()
        .environment(AppModel())
        .environment(ReleaseUpdateModel())
}

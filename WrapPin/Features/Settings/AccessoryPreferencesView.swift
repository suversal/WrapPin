import SwiftUI
import UIKit

struct ElevationReadout: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let height = model.terrain.metres {
            HStack {
                Label(model.locationMethod == .accessoryGPS && model.fixedAltitude != nil
                      ? String(localized: "Fixed altitude") : String(localized: "Terrain elevation"),
                      systemImage: "mountain.2")
                Spacer()
                Text("\(Int(height.rounded())) m").monospacedDigit()
            }.font(.caption).foregroundStyle(.secondary).padding(.vertical, 4)
        }
    }
}

enum LocationSettingsLink {
    static let direct = "App-Prefs:root=Privacy&path=LOCATION"

    @MainActor static func open() async {
        // These paths are best effort. Some OS releases accept a URL but
        // land on the Settings root, so always show the manual path as well.
        for path in [direct, "prefs:root=Privacy&path=LOCATION",
                     "settings-navigation://com.apple.Settings.PrivacyAndSecurity/LOCATION",
                     UIApplication.openSettingsURLString] {
            guard !Task.isCancelled, let url = URL(string: path) else { return }
            if await UIApplication.shared.open(url) { return }
        }
    }
}

struct AccessoryPreferencesView: View {
    @AppStorage("simulation.refreshSeconds") private var seconds = 15
    @AppStorage("simulation.refreshGuide") private var guide = true
    @AppStorage("simulation.durationMinutes") private var duration = 0
    @AppStorage("simulation.microDrift") private var microDrift = false
    @Environment(AppModel.self) private var model
    @State private var copied = false
    var body: some View {
        Form {
            Section {
                Picker("Automatic stop", selection: $duration) {
                    Text("Until stopped").tag(0)
                    ForEach([15, 30, 60, 120], id: \.self) { value in
                        Text("\(value) min").tag(value)
                    }
                }
#if os(iOS) && !targetEnvironment(simulator)
                if let end = model.deviceSession.accessorySession?.scheduledEnd {
                    LabeledContent("Scheduled stop") { Text(end, style: .time) }
                }
#endif
            } footer: {
                Text("Applies to the next accessory session, starting at the first confirmed location. iOS suspension can delay stopping.")
            }
            Section {
                Toggle("Floating refresh guide", isOn: $guide)
                Picker("Suggested wait", selection: $seconds) {
                    ForEach([7, 15, 30], id: \.self) { n in
                        Text("\(n) s").tag(n)
                    }
                }
                Button("Open Location Services") { Task { await LocationSettingsLink.open() } }
                    .disabled(!model.canChangeLocationMethod)
                Button(copied ? "Copied" : "Copy Settings link") {
                    UIPasteboard.general.string = LocationSettingsLink.direct
                    copied = true
                }
            } header: {
                Text("Location Services")
            } footer: {
                Text("If only Settings opens, go to Privacy & Security → Location Services. During simulation use Refresh Location Services on the map first. The main switch affects all apps.")
            }
            Section {
                Toggle("Subtle stationary drift (±0.5 m)", isOn: $microDrift)
                    .onChange(of: microDrift) { _, enabled in
#if os(iOS) && !targetEnvironment(simulator)
                        model.deviceSession.accessorySession?.microDriftEnabled = enabled
#endif
                    }
            } header: {
                Text("GPS signal")
            } footer: {
                Text("Adds natural ±0.5 m micro-drift while stationary after confirmation. Satellite count, HDOP, and EGM96 geoid height are always synthesized automatically.")
            }
            Section {
                NavigationLink("Network rules for location drift") { LocationRuleView() }
            } footer: {
                Text("Optional rule templates only. WrapPin never changes the proxy or VPN.")
            }
        }.navigationTitle("Location refresh").navigationBarTitleDisplayMode(.inline)
    }
}

private struct LocationRuleView: View {
    @State private var format = LocationRuleFormat.module
    @State private var copied = false
    var body: some View {
        Form {
            Section {
                Text("These rules block two Apple location hosts across the device. Other apps may lose location accuracy or take longer to find you. They cannot guarantee a stable location.")
                Text("Use only for a controlled test. Remove the rules when finished and verify real location before navigation.")
            }
            Section {
                Picker("Rule format", selection: $format) {
                    ForEach(LocationRuleFormat.allCases, id: \.self) { item in
                        Text(verbatim: item.rawValue).tag(item)
                    }
                }.pickerStyle(.inline)
                Text(verbatim: format.snippet).font(.footnote.monospaced()).textSelection(.enabled)
                Button(copied ? "Copied" : "Copy rules") {
                    UIPasteboard.general.string = format.snippet
                    copied = true
                }
                ShareLink(item: format.snippet)
            } footer: {
                Text("Rule fragments only. Check the syntax and order in your client. Keep a copy of the original configuration.")
            }
        }
        .onChange(of: format) { copied = false }
        .navigationTitle("Network rules for location drift").navigationBarTitleDisplayMode(.inline)
    }
}

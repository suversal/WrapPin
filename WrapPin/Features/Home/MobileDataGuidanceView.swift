import SwiftUI

struct MobileDataGuidanceView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    let guidance: MobileDataGuidance
    let tunnelHandoffApp: TunnelHandoffApp
    let usesBuiltInTunnel: Bool
    let isUsingMobileData: Bool
    var availableHeight: CGFloat = 600
    let onOpenTunnelApp: () -> Void
    let onRetry: () -> Void
    let onUseMobileData: () -> Void
    let onMobileDataOff: () -> Void
    let onCancel: () -> Void
    let onDone: () -> Void

    var body: some View {
        ViewThatFits(in: .vertical) {
            content
            ScrollView(.vertical, showsIndicators: false) {
                content
            }
            .frame(maxHeight: MapLayoutMetrics.modalCardMaxHeight(availableHeight: availableHeight))
        }
        .padding(.horizontal, dynamicTypeSize.isAccessibilitySize ? 20 : 28)
        .padding(.top, 12)
        .padding(.bottom, 26)
        .frame(maxWidth: 520)
        .liquidGlassSurface(
            in: RoundedRectangle(cornerRadius: 34, style: .continuous),
            prominentShadow: true
        )
    }

    private var content: some View {
        VStack(spacing: 22) {
            Capsule()
                .fill(.secondary.opacity(0.45))
                .frame(width: 38, height: 5)

            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: iconColours,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(
                        width: dynamicTypeSize.isAccessibilitySize ? 68 : 82,
                        height: dynamicTypeSize.isAccessibilitySize ? 68 : 82
                    )

                Image(systemName: iconSymbol)
                    .font(.system(size: 32, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(spacing: 10) {
                Text(title)
                    .font(.title2.bold())

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if guidance == .connectionHelp {
                Label(
                    "WrapPin has not found the paired iPhone's device connection yet.",
                    systemImage: "lock.shield"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Button("Try Again", action: onRetry)
                    .wrapPinPrimaryButton()
                    .frame(maxWidth: .infinity)

                if !usesBuiltInTunnel {
                    Button(openTunnelAppTitle, action: onOpenTunnelApp)
                        .wrapPinSecondaryButton()
                }

                if TunnelHandoffPolicy.offersMobileDataWorkaround(for: tunnelHandoffApp) {
                    Button("I'm Using Mobile Data", action: onUseMobileData)
                        .wrapPinSecondaryButton()
                }

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else if guidance == .turnOff {
                HStack(spacing: 9) {
                    ProgressView()
                    Text("Detecting this iPhone…")
                        .font(.subheadline.weight(.semibold))
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 11)
                .background(.thinMaterial, in: Capsule())

                Label(
                    "WrapPin should continue automatically. If it doesn't, tap Continue.",
                    systemImage: "checkmark.seal.fill"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)

                Button("Continue", action: onMobileDataOff)
                    .wrapPinPrimaryButton()
                    .frame(maxWidth: .infinity)

                if !usesBuiltInTunnel {
                    Button(openTunnelAppTitle, action: onOpenTunnelApp)
                        .wrapPinSecondaryButton()
                }

                Button("Cancel", role: .cancel, action: onCancel)
                    .foregroundStyle(.secondary)
            } else {
                Label("Location is active", systemImage: "location.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.green)

                Button("Done", action: onDone)
                    .wrapPinPrimaryButton()
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private var title: String {
        switch guidance {
        case .connectionHelp:
            if !usesBuiltInTunnel,
               TunnelHandoffPolicy.recommendsWiFiWhenUnavailable(for: tunnelHandoffApp),
               isUsingMobileData {
                String(format: NSLocalizedString("Use Wi-Fi with %@", comment: ""), tunnelHandoffApp.title)
            } else {
                String(localized: "Still Connecting")
            }
        case .turnOff:
            String(localized: "Turn Mobile Data Off")
        case .turnBackOn:
            String(localized: "Turn Mobile Data Back On")
        }
    }

    private var message: String {
        switch guidance {
        case .connectionHelp:
            if usesBuiltInTunnel {
                return String(localized: "Check that WrapPin's built-in tunnel is connected, then try again. If you are using mobile data, follow the mobile data steps below.")
            }
            if TunnelHandoffPolicy.recommendsWiFiWhenUnavailable(for: tunnelHandoffApp), isUsingMobileData {
                return String(
                    format: NSLocalizedString("%@ may not provide the device connection WrapPin needs over mobile data. Connect to Wi-Fi, keep a compatible tunnel on, then return and try again.", comment: ""),
                    tunnelHandoffApp.title
                )
            } else if tunnelHandoffApp == .shadowrocket {
                return String(localized: "In Shadowrocket, open Settings → Other and enable Include Route 10.7.0.1/32. Reconnect on Wi-Fi and retry. If it still fails, try LocalDevVPN with the same pairing file.")
            } else {
                return String(localized: "Make sure the selected app's tunnel is connected, then try again. Choose mobile data only when you're actually using 4G or 5G.")
            }
        case .turnOff:
            if usesBuiltInTunnel {
                return String(localized: "Keep the built-in tunnel connected, switch mobile data off briefly, then return to WrapPin.")
            }
            return String(localized: "Make sure LocalDevVPN is connected, switch mobile data off briefly, then return to WrapPin.")
        case .turnBackOn:
            return String(localized: "The secure location session is ready. You can restore mobile data now; spoofing will continue over 5G.")
        }
    }

    private var openTunnelAppTitle: String {
        String(format: NSLocalizedString("Open %@", comment: ""), tunnelHandoffApp.title)
    }

    private var iconColours: [Color] {
        switch guidance {
        case .connectionHelp: [.purple, .indigo]
        case .turnOff: [.indigo, .blue]
        case .turnBackOn: [.green, .teal]
        }
    }

    private var iconSymbol: String {
        switch guidance {
        case .connectionHelp: "lock.shield.fill"
        case .turnOff: "antenna.radiowaves.left.and.right"
        case .turnBackOn: "checkmark"
        }
    }
}

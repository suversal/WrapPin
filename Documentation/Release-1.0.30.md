# WrapPin 1.0.30 (Build 123)

[简体中文](Release-1.0.30.zh-CN.md)

- Fix a misleading pairing rejection message when the connection closes during the initial handshake ([#79](https://github.com/suversal/WrapPin/issues/79)). WrapPin retries an early disconnect once on a new connection.
- Connection checks now require a valid pairing handshake response. The iPhone still verifies the saved pairing when a location session starts.
- Shadowrocket connections use the device route at `10.7.0.1` to avoid other addresses on the same subnet.

If you still see `UnexpectedEof`, keep the pairing file, enable **Include Route 10.7.0.1/32** in Shadowrocket under **Settings → Other**, then reconnect the VPN on Wi-Fi. Try LocalDevVPN with the same pairing file to compare results. [Troubleshooting](ShadowrocketIntegration.md)

Both IPAs are unsigned and require iOS/iPadOS 18.0 or later. Use Standard for SideStore. Tunnel requires matching Packet Tunnel signing profiles for the app and its embedded extension. Upgrade the same edition with the existing signing identity. [Installation guide](Installation.md)

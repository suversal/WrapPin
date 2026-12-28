# WrapPin releases

## WrapPin 1.0.30 — Build 123

Connection checks now require a pairing handshake. The app retries an early disconnect once and uses the dedicated Shadowrocket device route. [Downloads](https://github.com/suversal/WrapPin/releases/tag/v1.0.30) · [Release notes](../Documentation/Release-1.0.30.md) · [Verification](PairingHandshake-build123/测试说明.md) · [Receipt](PairingHandshake-build123/receipt.json).

Xcode 27.2 (27B52). Both Debug simulator builds and Release device archives passed. All 20 native tests passed, including simulated disconnects. The reported iOS 26.6.2 device and Shadowrocket setup remain unverified.

- `WrapPin-Standard-1.0.30-build123-unsigned.ipa`
  - SHA-256 `ea73936f6dda5d4afaffd85feef581cf06c13a21a293294938ca595deb42baf2`
- `WrapPin-Tunnel-1.0.30-build123-unsigned.ipa`
  - SHA-256 `157ffb7f897b07749bbab731cc0e2013e41fbc2b9df666a32d9ef1aeb58e0f1c`

## WrapPin 1.0.29 — Build 108

Adds Straight line / Walking / Driving road routing to custom routes, fixes closing a custom route preview leaving the destination pinned, and reopens the custom route editor after stopping simulation. [Release notes](../Documentation/Release-1.0.29.zh-CN.md) · [Verification](CustomRoadRoutes-build108/测试说明.md) · [Receipt](CustomRoadRoutes-build108/receipt.json).

Downloads: [WrapPin 1.0.29](https://github.com/suversal/WrapPin/releases/tag/v1.0.29).

## WrapPin 1.0.28 — Build 107

Fixes iOS 26+ Liquid Glass back/close button taps, adapts layouts and orientations for iPhone Duo and landscape split-sidebar views, and improves safe-area and short-screen layout handling. [Release notes](../Documentation/Release-1.0.28.zh-CN.md) · [Verification](iPhoneDuoAndGlassFixes-build107/测试说明.md) · [Receipt](iPhoneDuoAndGlassFixes-build107/receipt.json).

Downloads: [WrapPin 1.0.28](https://github.com/suversal/WrapPin/releases/tag/v1.0.28).

## WrapPin 1.0.27 — Build 106

Adds saved custom routes, recent map searches, iOS 26+ Liquid Glass UI refinements, improved dock drag physics and map overlay polish. [Release notes](../Documentation/Release-1.0.27.zh-CN.md) · [Verification](SavedCustomRoutes-build106/测试说明.md) · [Receipt](SavedCustomRoutes-build106/receipt.json).

Downloads: [WrapPin 1.0.27](https://github.com/suversal/WrapPin/releases/tag/v1.0.27).

## WrapPin 1.0.26 — Build 96

Adds a separate simulated target marker, fixed-crosshair precision selection, and a visible rename button for favourites. [Release notes](../Documentation/Release-1.0.26.zh-CN.md) · [Verification](PrecisionSelection-build96/测试说明.md) · [Receipt](PrecisionSelection-build96/receipt.json).

Downloads: [WrapPin 1.0.26](https://github.com/suversal/WrapPin/releases/tag/v1.0.26).

## WrapPin 1.0.25 — Build 93

Unifies domestic route-search suggestions before and after submit, adds tapped places directly, and shows consistent add icons. [Release notes](../Documentation/Release-1.0.25.zh-CN.md) · [Verification](UnifiedSuggestions-build93/测试说明.md) · [Receipt](UnifiedSuggestions-build93/receipt.json).

Downloads: [WrapPin 1.0.25](https://github.com/suversal/WrapPin/releases/tag/v1.0.25).

## WrapPin 1.0.24 — Build 88

Custom routes and local GPX import without Apple walking directions, a unified 0.1–240 km/h speed slider, and improved draggable map panels. See [release notes](../Documentation/Release-1.0.24.zh-CN.md), [verification](CustomRoutes-build88/测试说明.md) and [package receipt](CustomRoutes-build88/receipt.json).

Downloads are attached to [WrapPin 1.0.24](https://github.com/suversal/WrapPin/releases/tag/v1.0.24).

## 1.0.23 (Build 75)

Created 16 November 2026 using Xcode 27.0 (27A266a), from source commit `f4ad0d4667616c277ea2d51442b24236562cf33e` with `scripts/package-ipa.sh all`. Both unsigned packages target iOS/iPadOS 18.0+; see [release notes](../Documentation/Release-1.0.23.md) and the [receipt](PairingReset-build75/receipt.json).

- Standard: `WrapPin-Standard-1.0.23-build75-unsigned.ipa`; SHA-256 `2101fc1168c538562af9f0147c66073c2715b32d57fd182951b01764784d1e5a`; 6936160 bytes.
- Tunnel: `WrapPin-Tunnel-1.0.23-build75-unsigned.ipa`; SHA-256 `6bd85c31daa5fba44c4b697915960f593bd08fcc56d650c29eb56c75d24ac9d5`; 6993495 bytes.

All 15 offline checks and 15 native Rust tests passed. Both editions' Debug device/simulator builds and Release archives passed; package checks cover versions, architecture, minimum OS, iPhone/iPad families, extension layout, Standard linkage, unsigned state, legal resources and byte-for-byte archive agreement. The native xcframework was rebuilt for both iOS arm64 slices. Affected-device PIN pairing, beta-system behavior, signed installation and long locked-screen/background acceptance remain pending.

## 1.0.22 (Build 74)

Created 12 November 2026 using Xcode 27.0 (27A266a) and `scripts/package-ipa.sh all`. Both unsigned packages target iOS/iPadOS 18.0+; see [release notes](../Documentation/Release-1.0.22.md) and the [receipt](LocationContinuity-build74/receipt.json).

- Standard: `WrapPin-Standard-1.0.22-build74-unsigned.ipa`; SHA-256 `868eead7328847473c7e2b7ff3f11c9bdeb84132ebef0e417c83db5c6c35e735`; 6923608 bytes.
- Tunnel: `WrapPin-Tunnel-1.0.22-build74-unsigned.ipa`; SHA-256 `e2c47e3886dd197c9b91eb32924081844f61d4a6d042226ec5d3a34ef00c8551`; 6979578 bytes.

Both device Debug builds, Release archives, all 13 offline checks and IPA checks passed. All packaged files match their archives. The native engine is unchanged; overseas-search configuration is retained and telemetry remains unconfigured. Physical installation and long locked-screen/background regression are pending.

## 1.0.21 (Build 71)

Created 7 November 2026 (Asia/Shanghai), using Xcode 27.0 (27A266a) and `scripts/package-ipa.sh all` from source commit `e227b46624120696c82653a5dabd89ca9b864485`. Unsigned release packages for [v1.0.21](https://github.com/suversal/WrapPin/releases/tag/v1.0.21). Subsequent release-documentation changes do not alter the packaged source. Both editions target iOS 18.0 and include the collapsible iPad landscape sidebar and bottom-docked portrait cards.

- Standard: `WrapPin-Standard-1.0.21-build71-unsigned.ipa`; SHA-256 `d576b512ee3d38e7aeb8468de9b2577a89b776fef765404ec2d4f88f0e62feea`; 6914083 bytes.
- Tunnel: `WrapPin-Tunnel-1.0.21-build71-unsigned.ipa`; SHA-256 `11fdce6da3718805a341be47a1140156f172da36a29db492e19af54503b7954f`; 6973372 bytes.

Both device Debug builds, both Release archives, all 11 offline checks and package checks passed. Packaged app files match their archive bytes; versions, minimum OS in plist/Mach-O, arm64, iPhone/iPad families, orientations, extension layout, Standard linkage, licenses and unsigned layout passed. Existing overseas search configuration is preserved and telemetry remains unconfigured. The native engine is unchanged.

Six UI checks across iPad mini and a 375 pt iPhone passed using synthetic active-location/route states in a temporary project on the existing iOS 26.3.1 runtime. They cover bottom docking, both iPad landscape orientations, sidebar hide/restore, fixed/route disclosure, Pause/Resume and Stop confirmation access, maximum accessibility text, dark mode and the reduced-motion rendering branch. They do not validate real pairing/location/restoration. Task-owned test apps were removed and original device settings/shutdown states restored.

The user reported working location and landscape on iPad iOS 26 before these refinements, without separately recording build/edition. Build 71 physical acceptance, actual window resizing, iOS 18 runtime, the wider iOS 26 range and iOS 27 pairing regression remain pending. See the [receipt](PanelLayout-build71/receipt.json), [Chinese test instructions](PanelLayout-build71/测试说明.md) and [layout validation](../Documentation/iPadLayout.md). Build 70 packages below remain unchanged.

## Local compatibility candidate — 1.0.21 Build 70

Created 6 November 2026 (Asia/Shanghai), using Xcode 27.0 (27A266a) and `scripts/package-ipa.sh all` from source commit `4a42f48b67027709a9057d6eb716bafc7737695a`. Not publicly released. Both editions target iOS 18.0 and include native iPad orientation/layout support. Subsequent package-record documentation does not change the packaged source.

- Standard: `WrapPin-Standard-1.0.21-build70-unsigned.ipa`; SHA-256 `6f25f4a49d0c02b06a8390fdef7f7bffec8026a190f8c8bdd225ac2e5ad118f6`; 6905026 bytes.
- Tunnel: `WrapPin-Tunnel-1.0.21-build70-unsigned.ipa`; SHA-256 `bf333b87f104d336eb5bdf133e0e90bf79f74d7154d22681a03cf608c54a8d1f`; 6962249 bytes.

Both device Debug builds, all 11 offline checks, both Release archives and package checks passed. IPA checks cover versions, arm64, minimum OS in plist and Mach-O, iPhone/iPad families, iPad orientations, extension inclusion/absence, no embedded signing profiles, and preservation of the existing overseas search configuration. Standard has no NetworkExtension linkage. The native engine is unchanged.

iOS 18–26 imports a computer-generated RPPairing file; iOS 27 keeps on-device PIN pairing. Only two packages are needed. iOS 18 runtime, iPad physical pairing/location, Tunnel and full iOS 27 regression still need acceptance; prior initial iOS 26.5 success was on Standard Build 69.

See the [receipt](Compatibility-build70/receipt.json), [Chinese test instructions](Compatibility-build70/测试说明.md), [candidate notes](../Documentation/Release-1.0.21.md) and [iPad layout validation](../Documentation/iPadLayout.md). Build 69 packages below remain unchanged.

## Local iOS 26 compatibility candidate — 1.0.21 Build 69

Not published. Both unsigned packages and their SHA-256 hashes are recorded in [the receipt](iOS26-build69/receipt.json). See [Chinese test instructions](iOS26-build69/测试说明.md) and [candidate notes](../Documentation/Release-1.0.21.md). Minimum OS: iOS 26.0. Both Debug builds and Release archives, all 11 offline checks and package checks passed; the user reported initial Standard success on iOS 26.5 after saving and importing a verified Remote pairing record. The remaining physical-device regression is pending. These Build 69 packages remain unpublished; the current public distribution is Build 71 above.

## Active distribution tracks

- Public release: `v1.0.21` Build 71, with both editions attached to the same GitHub Release.
- Standard edition (SideStore and other self-signing): `WrapPin-Standard-1.0.21-build71-unsigned.ipa`, bundle ID `com.suversal.wrappin`.
- Tunnel edition (signing profiles with Packet Tunnel permission): `WrapPin-Tunnel-1.0.21-build71-unsigned.ipa`, bundle ID `com.suversal.wrappin.selfsigned`, extension `com.suversal.wrappin.selfsigned.tunnel`.

## 1.0.20 (Build 66)

- Created: 28 October 2026 (Asia/Shanghai) with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`, from commit `917bccd66392ca91180f8c412ad685cb6351f488`. Subsequent release-documentation changes do not alter the packaged source.
- Standard IPA: `WrapPin-Standard-1.0.20-build66-unsigned.ipa`; SHA-256 `7e2065489239572d983ebd08588d75e05d99221ba9e6f5ed32837f2b2dd4fb0b`; bundle ID `com.suversal.wrappin`; no Packet Tunnel extension or NetworkExtension linkage.
- Tunnel IPA: `WrapPin-Tunnel-1.0.20-build66-unsigned.ipa`; SHA-256 `427d0d4b995ce49dbd6aa092d24e554719fe76aae7fc622cd571d93aba273322`; bundle ID `com.suversal.wrappin.selfsigned`; contains `WrapPinTunnel.appex` with ID `com.suversal.wrappin.selfsigned.tunnel`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No signing profiles are embedded. A Geoapify API key is configured, so overseas search is enabled and the key is included in both packages. No TelemetryDeck identifiers were configured, so the build sends no usage statistics.
- Changes: overseas place search with Geoapify; more pasted coordinate formats; self-dismissing, animated map messages; underlying error kind in location-session diagnostics.
- Verification: all ten check scripts, all twelve Rust unit tests, both schemes in Debug and Release, both Release archives, ZIP integrity, identifiers, versions and extension presence or absence passed. The maintainer used overseas search on a physical iPhone with the Build 64 test package; the proxy requirement and persistent map messages it revealed are addressed. Builds 65 and 66 have not been installed on a device.
- Known issues: overseas search may need a proxy in mainland China; many overseas street addresses are not found; all installations share one free Geoapify quota; overseas points inside the mainland coordinate-mode envelope are still recommended GCJ-02. The quiet archive command printed `error: the following command failed with exit code 0 but produced no further output` before completing; explicit builds passed. Builds 64 and 65 were local test packages and were not published.
- Publication: GitHub Release `v1.0.20`.

See the [English](../Documentation/Release-1.0.20.md) and [Chinese](../Documentation/Release-1.0.20.zh-CN.md) build notes for details.

## 1.0.19 (Build 63)

- Created: 20 October 2026 (Asia/Shanghai) with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`, from commit `81c70a4b8cfe33e412a90b22d9d06cdf5a594795`. Subsequent release-documentation changes do not alter the packaged source.
- Standard IPA: `WrapPin-Standard-1.0.19-build63-unsigned.ipa`; SHA-256 `09cb9d4dc9754a5f41ebc55d6dd325356dc38006126ff9e3683d90330e5dcf10`; bundle ID `com.suversal.wrappin`; no Packet Tunnel extension or NetworkExtension linkage.
- Tunnel IPA: `WrapPin-Tunnel-1.0.19-build63-unsigned.ipa`; SHA-256 `b47260db83b7bcbbe1b67554856209ea1984b0147803e74b766d0572b284db76`; bundle ID `com.suversal.wrappin.selfsigned`; contains `WrapPinTunnel.appex` with ID `com.suversal.wrappin.selfsigned.tunnel`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No signing profiles are embedded. No TelemetryDeck identifiers were configured for this build, so it sends no usage statistics.
- Changes: App Shortcuts to simulate a favourite and to stop and restore the real location, with a Settings guide; Stash, Egern, Quantumult X and sing-box tunnel handoff apps; coordinate mode memory.
- Verification: all eight check scripts, all ten Rust unit tests, both schemes in Debug and Release, both Release archives, ZIP integrity, identifiers, versions, App Shortcuts metadata and extension presence or absence passed. The maintainer reported that the 1.0.18 Build 62 test package, with the same feature code, worked on a physical device, including both shortcuts, without recording individual cases. Build 63 has not itself been installed on a device.
- Known issues: shortcuts do not start while an interrupted simulation is pending, a route simulation is running, or setup and pairing are incomplete; recovery remains manual. The mobile-data limitation applies to third-party tunnel apps. The quiet archive command printed `error: the following command failed with exit code 0 but produced no further output` for a SwiftCompile step before completing; explicit builds passed. Build 62 was a local test package and was not published.
- Publication: GitHub Release `v1.0.19`.

See the [English](../Documentation/Release-1.0.19.md) and [Chinese](../Documentation/Release-1.0.19.zh-CN.md) build notes for details.

## 1.0.18 (Build 61)

- Created: 15 October 2026 (Asia/Shanghai) with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`, from commit `cd7a9ddca43320715b48a85e6c7832b1c79644a4`. Subsequent release-documentation changes do not alter the packaged source.
- Standard IPA: `WrapPin-Standard-1.0.18-build61-unsigned.ipa`; SHA-256 `a897774a0dee14f8c2c7a24a9c97eaa041d281c441f116d1613f5164d92aaa57`; bundle ID `com.suversal.wrappin`; no Packet Tunnel extension or NetworkExtension linkage.
- Tunnel IPA: `WrapPin-Tunnel-1.0.18-build61-unsigned.ipa`; SHA-256 `62e66c1036d1046532e30ed1d3e604f06403d8f01afa85988ad40e1d5d037ff2`; bundle ID `com.suversal.wrappin.selfsigned`; contains `WrapPinTunnel.appex` with ID `com.suversal.wrappin.selfsigned.tunnel`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No signing profiles are embedded. No TelemetryDeck identifiers were configured for this build, so it sends no usage statistics.
- Changes: bounded coordinate writes, recovery records and an immediate recovery entry after unconfirmed interruption or stop, background keep-alive error handling and foreground reconciliation, an optional background location indicator preference, and clarified tunnel handoff guidance.
- Verification: all eight check scripts, all ten Rust unit tests, both schemes in Debug and Release, both Release archives, ZIP integrity, identifiers, versions, resources, architectures and extension presence or absence passed. The maintainer reported that the main features passed physical-device testing with Build 60, without recording individual cases. Build 61 has the same feature code and has not itself been installed on a device.
- Known issues: recovery is manual; background continuity is not guaranteed; writes and clearing each have a 15-second deadline, so Stop can approach 30 seconds when a write completes near its deadline and clearing then times out. iOS controls the final indicator display and may remind users about background location. The existing mobile-data limitation of Shadowrocket, Surge and Loon is unchanged. The quiet archive command printed `error: the following command failed with exit code 0 but produced no further output` for a SwiftCompile step before completing; explicit builds and archive-to-package byte checks passed. Builds 56–60 were local test packages and were not published.
- Publication: GitHub Release `v1.0.18`.

See the [English](../Documentation/Release-1.0.18.md) and [Chinese](../Documentation/Release-1.0.18.zh-CN.md) build notes for details.

## 1.0.17 (Build 55)

- Created: 11 October 2026 with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`
- Standard IPA: `WrapPin-Standard-1.0.17-build55-unsigned.ipa`; SHA-256 `2a2bd8fb1c6462c11baff0bc7e42a7a7d1b02650ab5a1b9a3ac5acc2b718741f`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.17-build55-unsigned.ipa`; SHA-256 `a0c91e2a215165cc86ff0689d246752db9b974453e6ca7adbd682fa662bdf94f`; contains `WrapPinTunnel.appex`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No TelemetryDeck identifiers were configured for this build, so it sends no usage statistics.
- Changes: the selected-location card can be collapsed by swiping down or tapping its handle, and the choice is remembered; while collapsed, the coordinate mode is a small menu and the selector hint, copy button, route preview buttons and routine status line are hidden. No native engine change from Build 52.
- Verification: localization, failure-stage, background-session, coordinate-mode, route-recovery, tunnel-handoff and route-selection checks, both Release archives, IPA ZIP integrity, identifiers, versions and extension presence or absence passed. Native engine tests were not rerun because the engine is unchanged. The maintainer tried collapsing and expanding on a physical iPhone with local test Builds 53 and 54, without recording individual cases; Build 55 has the same feature code as Build 54 and has not itself been installed on a device.
- Known issues: at accessibility text sizes the card collapses through its handle only; the route preview card cannot be collapsed; the mobile-data limitation of Shadowrocket, Surge and Loon from 1.0.16 is unchanged. Each archive printed `error: the following command failed with exit code 0 but produced no further output` for a SwiftCompile step and then completed; its cause was not investigated. Builds 53 and 54 were local test builds and were not published.
- Publication: GitHub Release `v1.0.17`.

See [the 1.0.17 build notes](../Documentation/Release-1.0.17.md) for details.

## 1.0.16 (Build 52)

- Created: 10 October 2026 with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh standard` and `scripts/package-ipa.sh tunnel` from the same source state
- Standard IPA: `WrapPin-Standard-1.0.16-build52-unsigned.ipa`; SHA-256 `653efba12ee92a6a8b6749957850c7ee2f30fe89b6f5276dadd52c680a98ca5e`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.16-build52-unsigned.ipa`; SHA-256 `1e045e154fc268357fdd5e408c93b1b6b7eefd56529325782b2ef65d00d9d657`; contains `WrapPinTunnel.appex`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No TelemetryDeck identifiers were configured for this build, so it sends no usage statistics.
- Changes: Surge and Loon added as tunnel handoff apps; Shadowrocket is asked to connect through `shadowrocket://connect`; external-tunnel Wi-Fi guidance and diagnostics apply to all three; setup guides and importable Surge and Loon modules added. No native engine change from Build 48.
- Verification: localization, failure-stage, background-session, coordinate-mode, route-recovery, tunnel-handoff and route-selection checks, both Release archives, IPA ZIP integrity, identifiers, versions and extension presence or absence passed. Native engine tests were not rerun because the engine is unchanged. The maintainer installed both editions on a physical iPhone and confirmed the handoff to Shadowrocket, Surge and Loon.
- Known issues: the device connection through Shadowrocket, Surge or Loon is unreliable on mobile data and is not fixed in this build, so use Wi-Fi with these apps; the three apps do not return to WrapPin automatically. Builds 49 to 51 were local test builds and were not published.
- Publication: GitHub Release `v1.0.16`.

See [the 1.0.16 build notes](../Documentation/Release-1.0.16.md) for details.

## 1.0.15 (Build 48)

- Created: 8 October 2026 with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`
- Standard IPA: `WrapPin-Standard-1.0.15-build48-unsigned.ipa`; SHA-256 `58d30ab5801807708b9f0a04d59869cab684465212226b186966b32272a1b84d`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.15-build48-unsigned.ipa`; SHA-256 `eefaed0ff692454d610ff45b91780a5216d5c63a65001daa425eca5afb894522`; contains `WrapPinTunnel.appex`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No TelemetryDeck identifiers were configured for this build, so it sends no usage statistics.
- Changes: four connection failure messages from the native engine refer to the device tunnel instead of naming LocalDevVPN; both xcframework slices rebuilt. No other change from Build 47.
- Verification: localization, failure-stage, background-session, coordinate-mode, route-recovery, tunnel-handoff and route-selection checks, native engine tests, both Release archives, IPA ZIP integrity, identifiers, versions and extension presence or absence passed. Build 48 has not been installed on a device and the wording change was not device-tested on its own.
- Known issues: resuming an interrupted route replans with the suggested route only.
- Publication: GitHub Release `v1.0.15`.

See [the 1.0.15 build notes](../Documentation/Release-1.0.15.md) for details.

## 1.0.14 (Build 47)

- Created: 8 October 2026 with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`
- Standard IPA: `WrapPin-Standard-1.0.14-build47-unsigned.ipa`; SHA-256 `5b538b6d8c900664bb26421354ea966fe8305779009e13448afc272f703c62f9`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.14-build47-unsigned.ipa`; SHA-256 `77eada290adc810fed300df26f6b54a1916ca88fadce0b0d49bc9a5f1408a531`; contains `WrapPinTunnel.appex`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. No TelemetryDeck identifiers were configured for this build, so it sends no usage statistics.
- Changes: alternative routes in walking and driving previews; the location engine reports failure stage codes and observes a stop during connection, which required rebuilding both xcframework slices; fixes for Chinese failure stages, the current-location button after restore, tunnel-app naming and Device Setup localization; the tunnel edition's update check.
- Verification: localization, failure-stage, background-session, coordinate-mode, route-recovery, tunnel-handoff and route-selection checks, native engine tests, both Release archives, IPA ZIP integrity, identifiers, versions and extension presence or absence passed. Build 47 itself has not been installed on a device; the maintainer reported on 8 October 2026 that the Build 46 packages of both editions, with the same feature code, passed device testing.
- Known issues: a few connection failure messages still name LocalDevVPN when another tunnel is in use; resuming an interrupted route replans with the suggested route only.
- Publication: GitHub Release `v1.0.14`.

See [the 1.0.14 build notes](../Documentation/Release-1.0.14.md) for details.

## 1.0.13 (Builds 42–46, device-test packages)

- Created: 6–8 October 2026 with Xcode 27.0 (`27A266a`); unsigned test packages for the maintainer only, not published.
- Build 42 (Standard): failure stage codes and prompt stop while connecting; SHA-256 `c64e3791c2f1181719f00ddbdc61db2cbccf496dc6b8b7d41142207ef5a38e74`.
- Build 43 (Standard): Device Setup localization; SHA-256 `0ebf747928c4c8c881d68bb0cce47f02d7210fa989b67adb8e3500c330318bbf`.
- Build 44 (Standard): simulated fixes ignored after restore; selected tunnel app named in the interface; SHA-256 `9b8c043a7491fcccb33385a219ec1ba649525563c5c65c3d096d7f11b3b85099`.
- Build 45 (both editions): tunnel-app button opens the installed app; Standard SHA-256 `0bb91e849df93c124d63c02c29f2a99489e55e1e314daf212566362fb330d70b`, Tunnel SHA-256 `8c6389581446a6db4454b384c1010b9b711147c9acef39e75e8b35211d237b69`.
- Build 46 (both editions): alternative routes; Standard SHA-256 `80c1e69360db34c0836f345c53fbbdea1412c645c318eee21897a4652202fa26`, Tunnel SHA-256 `62be1fc440cba99709a30e7fc4f6137a43c3ef2d3213f3dcd639863754a8b12c`.
- Verification: the maintainer reported that Standard Builds 45 and 46 and Tunnel Builds 45 and 46 passed device testing; the individual test cases were not recorded here.

## 1.0.13 (Build 41)

- Created: 4 October 2026 with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`
- Standard IPA: `WrapPin-Standard-1.0.13-build41-unsigned.ipa`; SHA-256 `794ce2cc86f27eb1b9d21183db04cddf3ce3608e7393869bb79e9955e316fcbc`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.13-build41-unsigned.ipa`; SHA-256 `8d4c8f27c3e640d24f5db02b18a4dfc4ee54cb024a48ca982a8f04a912c4ee58`; contains `WrapPinTunnel.appex`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+.
- Changes: first public release with both editions; version metadata 1.0.13; the tunnel app's Xcode target is now named `WrapPinTunnelEdition`. Feature code is the same as Build 40.
- Verification: localization, background-session and failure-stage checks, both Release archives, IPA ZIP integrity, identifiers, versions and extension presence or absence passed. Build 41 itself has not been installed on a device; the maintainer reported that the Build 40 packages passed device testing.
- Publication: GitHub Release `v1.0.13`.

See [the 1.0.13 build notes](../Documentation/Release-1.0.13.md) for details.

## 1.0.12 (Build 40, dual-edition candidate)

- Created: 4 October 2026 with Xcode 27.0 (`27A266a`) using `scripts/package-ipa.sh all`
- Standard IPA: `WrapPin-Standard-1.0.12-build40-unsigned.ipa`; SHA-256 `d4cabc599d1a2f72116c851103d85654b277450e8299c5c6abae14bc3523b0f3`; bundle ID `com.suversal.wrappin`; no Packet Tunnel extension and no NetworkExtension linkage.
- Tunnel IPA: `WrapPin-Tunnel-1.0.12-build40-unsigned.ipa`; SHA-256 `fb075813280cfa772bf51d80953d4b9de9452eb9ae3846d13c3e2fcdd4f6e6ea`; bundle ID `com.suversal.wrappin.selfsigned`; extension ID `com.suversal.wrappin.selfsigned.tunnel`.
- Changes: built-in tunnel code is compiled only into the tunnel edition; version, build and timestamp come from `Configuration/Version.xcconfig` for all targets; a tunnel stopped outside the app no longer stays marked as manually kept running; added the missing Simplified Chinese address hint.
- Verification: both Release archives, localization check, IPA ZIP integrity, identifiers, versions and extension presence or absence passed. The maintainer reported on 4 October 2026 that both packages passed device testing; the individual test cases were not recorded here.

## 1.0.12 (Build 38, internal dual-edition comparison)

- Created: 4 October 2026 with Xcode 27.0 (`27A266a`)
- Standard IPA: `WrapPin-Standard-1.0.12-build38-unsigned.ipa`; SHA-256 `e432b8ebf0f38012351b36f41ed77d33710b9c16baa6b4d612a724423ce16516`; bundle ID `com.suversal.wrappin`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.12-build38-unsigned.ipa`; SHA-256 `2c2322219ebb6526d6d6e70ae22fdb52fb42e59faed221bf71d126b172f8de2c`; bundle ID `com.suversal.wrappin.selfsigned`; extension ID `com.suversal.wrappin.selfsigned.tunnel`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+. The Home Screen names and LocalDevVPN return URL schemes are distinct, enabling side-by-side installation when both signing profiles are valid. Their settings and pairing records are separate.
- Verification: both archives succeeded; IPA ZIP integrity, identifiers, names, URL schemes, required resources, code architecture and extension presence or absence passed. Final SideStore and paid-signature device installation remains untested. Build 38 Standard must not be distributed to existing SideStore users. The signing team must provide Packet Tunnel profiles for both new tunnel IDs.

See [the tunnel test guide](../Documentation/BuiltInTunnelResearch.zh-CN.md) for signing and device checks.

## 1.0.12 (Build 37, dual-edition device test)

- Created: 4 October 2026 with Xcode 27.0 (`27A266a`)
- Standard IPA: `WrapPin-Standard-1.0.12-build37-unsigned.ipa`; SHA-256 `98ba8c8370f0603d54c834c23928b4e3af5b55831493ea1629f785c21f8299df`; no Packet Tunnel extension.
- Tunnel IPA: `WrapPin-Tunnel-1.0.12-build37-unsigned.ipa`; SHA-256 `7f3920066cb168ea6cd52c2741fe3d64541055dad54a6fc2c2488396cffee2d5`; contains `WrapPinTunnel.appex`.
- Both: optimized unsigned Release Archive, arm64 iPhone, iOS 27+, bundle ID `com.suversal.wrappin`.
- Changes: separate build schemes from one source tree; dedicated tunnel settings page, editable local IPv4/CIDR, and recovery guidance for a disabled VPN configuration.
- Verification: both archives succeeded; ZIP integrity, package identity, required resources and extension presence/absence passed. A user installed the Standard IPA through SideStore, but iOS then showed “Unable to Verify App” for the SideStore developer identity and would not launch it. The signed installation has not passed device acceptance; the trust-verification cause is still under investigation. Tunnel Build 37 has not been retested on device.
- Signing: standard edition can be signed by SideStore; tunnel edition needs profiles with Packet Tunnel permission for both app and extension. The unsigned IPAs cannot be installed as-is.

See [the tunnel test guide](../Documentation/BuiltInTunnelResearch.zh-CN.md) for the device test sequence.

## 1.0.12 (Build 32)

- Created: 28 September 2026
- Package: `WrapPin-1.0.12-build32.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `6f700a8ce62b2e03e31bb4217d45971b4972b3f62dae8df134091232fc9d9999`
- Changes: applies the selected GCJ-02 correction or unchanged WGS84 mode to walking and driving route starts, movement updates, destinations, return trips and interrupted-session recovery.
- Verification: source checks, Release Archive and IPA identity/integrity checks passed. The same feature code passed physical-device testing in the local Build 32 test package; the formal package was rebuilt after applying the 1.0.12 version metadata.
- Known issues: coordinate-mode selection remains source- and region-dependent; third-party simulated-location acceptance and device-tunnel reachability are unchanged.
- Publication: GitHub Release `v1.0.12`.

See [the 1.0.12 build notes](../Documentation/Release-1.0.12.md) for details.

## 1.0.11 (Build 31)

- Created: 23 September 2026
- Package: `WrapPin-1.0.11-build31.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `dc0c622184d258341c47bd64356a04834a447eaee1231034de9ec082eac1ab45`
- Changes: custom walking speed now adjusts in 0.1 km/h steps; driving speed now adjusts in 1 km/h steps. Ranges and defaults are unchanged.
- Verification: source checks, Release Archive and IPA identity/integrity checks passed. Build 31 has not yet been independently installed or exercised on an iPhone.
- Known issues: this release does not change route planning, coordinate handling or third-party simulated-location acceptance.
- Publication: GitHub Release `v1.0.11`.

See [the 1.0.11 build notes](../Documentation/Release-1.0.11.md) for details.

## 1.0.10 (Build 30)

- Created: 22 September 2026
- Package: `WrapPin-1.0.10-build30.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `f0b152dd54ec110f45ef206cb4fb910da44afb1794701c3890a9e7c27d0d84e2`
- Changes: selectable WGS84/GCJ-02 fixed-location modes, compact route preview, automatic public-release check and location callback diagnostics.
- Verification: source checks, Release Archive and IPA identity/integrity checks passed. Earlier coordinate-mode test builds were exercised on an iPhone; Build 30 has not yet been independently installed or visually checked.
- Known issues: neither coordinate mode guarantees accurate display everywhere or acceptance by third-party apps; Shadowrocket on cellular may still lack the required device connection.
- Publication: GitHub Release `v1.0.10`.

See [the 1.0.10 build notes](../Documentation/Release-1.0.10.md) for details.

## 1.0.9 (Build 18)

- Created: 22 September 2026
- Package: `WrapPin-1.0.9-build18.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `95f5a5977efab2c1cdf447e949a3defb1ecbc4be673294c31b64674f136e2f07`
- Changes: optional 1–12 km/h custom walking speed with recovery, plus consistently aligned Settings icons.
- Verification: custom speed passed physical-iPhone testing in Build 16; Settings icons passed in Build 17. Localization, native-error, background-session, tunnel-policy, route-recovery, Release Archive and IPA identity/integrity checks passed. Build 18 itself has not yet been installed independently.
- Known issues: no coordinate-offset fix or guarantee that third-party apps accept simulated locations; regional and carrier feature eligibility is unchanged. Shadowrocket on cellular may still lack a compatible paired-device connection.
- Publication: GitHub Release `v1.0.9`.

See [the 1.0.9 build notes](../Documentation/Release-1.0.9.md) for details.

## 1.0.8 (Build 15)

- Created: 22 September 2026
- Package: `WrapPin-1.0.8-build15.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `fcd97b69d1a07e64fd157209e40e89d8c639537b1a0eaf8ed5f69a122f3fb8ca`
- Changes: adds a LocalDevVPN/Shadowrocket handoff choice and clearer Wi-Fi/cellular tunnel guidance. It does not read another app's VPN switch or change location accuracy.
- Verification: localization, native failure classification, background-session lifecycle, tunnel-handoff policy and route-recovery checks passed. The Release Archive and IPA payload, identity, arm64 architecture, unsigned state, privacy manifest and legal resources were checked. After the first IPA triggered `SideSign.Archive.Error 1`, the same Build 15 app was repackaged with `ditto`; the user confirmed that this package installed on an iPhone. Wi-Fi/cellular × both tunnel apps has not been fully verified on the final package. The exact cause of the first installation failure remains unconfirmed.
- Known issue: Shadowrocket on cellular may not expose the paired-device connection; use Wi-Fi or LocalDevVPN. LocalDevVPN on cellular retains its app handoff on each new session. Optional anonymous telemetry is inactive in this public-source build because its ingestion identifiers are blank.
- Publication: GitHub Release `v1.0.8`.

See [the 1.0.8 build notes](../Documentation/Release-1.0.8.md) for details.

## 1.0.7 (Build 11)

- Created: 21 September 2026
- Package: `WrapPin-1.0.7-build11.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `070199959d635c1dda049fd2186c8800920dd167648272788a65bc60db2e86fc`
- Changes: adds driving-route preview and constant-speed location simulation, with mode/speed recovery.
- Publication: GitHub Release `v1.0.7`.

See [the 1.0.7 build notes](../Documentation/Release-1.0.7.md) for details.

## 1.0.6 (Build 9)

- Created: 17 September 2026
- Package: `WrapPin-1.0.6-build9.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `3ac594075b005162bcd3bd7521400b5d96cceeb7db046882060c0f1bc3a0d499`
- Changes: removes the SideStore-sensitive `BGTaskScheduler` dependency from pairing and location startup, adds a Core Location background keep-alive for active simulations, and reports background-session health in Connection Health.
- Verification: localization, native failure classification, background-session lifecycle, Xcode Release Archive, IPA payload, version, architecture, unsigned state, privacy manifest and legal resources were checked. Basic SideStore physical-device testing found no major problem; more affected-device coverage remains welcome.
- Known issue: this release does not change map coordinates or claim to fix the previously observed walking or mainland-China map offset.
- Publication: GitHub Release `v1.0.6`.

See [the 1.0.6 build notes](../Documentation/Release-1.0.6.md) for details.

## 1.0.5 (Build 6)

- Created: 15 September 2026
- Package: `WrapPin-1.0.5-build6.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `723fb61fe08ce9cb7fa99b98875838c3a2770cc61470bd4e9a97efe8728df00b`
- Changes: improves worldwide map-selection address resolution, prevents unresolved loading text from entering saved places, refreshes older unresolved entries, and shows exact coordinates when no readable address is available.
- Verification: Xcode Release Archive, localization, native failure checks, IPA payload, version, architecture, unsigned state, privacy manifest and legal resources were checked. The address-resolution changes passed a SideStore physical-device test.
- Publication: GitHub Release `v1.0.5`.

See [the 1.0.5 build notes](../Documentation/Release-1.0.5.md) for details.

## 1.0.4 (Build 5)

- Created: 15 September 2026
- Package: `WrapPin-1.0.4-build5.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `a887d4a8f86bf51317eb47ad65475f1b71487cd101f905984429276aaa99a037`
- Changes: aligns the X profile icon with the other Community icons, changes the Chinese label to “关注我”, and refreshes the README.
- Verification: Xcode Release Archive completed and the IPA payload, version, architecture, unsigned state, required legal resources, Chinese label and X profile URL were checked. Physical-device installation and visual acceptance remain pending.
- Publication: GitHub Release `v1.0.4`.

See [the 1.0.4 build notes](../Documentation/Release-1.0.4.md) for details.

## 1.0.3 (Build 4)

- Created: 15 September 2026
- Package: `WrapPin-1.0.3-build4.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `bee2a4f7d29f69d844dc005239c67efbf07276b4a6a1ba206a3ddced4caec605`
- Changes: adds an X profile link to the Community section in Settings.
- Verification: Xcode Release Archive completed and the IPA payload, version, architecture, unsigned state, required legal resources and X profile entry were checked. Physical-device installation is delegated to the release tester.

See [the 1.0.3 release notes](../Documentation/Release-1.0.3.md) for details.

## 1.0.2 (Build 3)

- Created: 14 September 2026
- Package: `WrapPin-1.0.2-build3.ipa`
- Build: optimized unsigned Xcode Release Archive, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `68c8fe1d5ec67f8a0e38108775590036bfe38c294880740d532c0267371b5937`
- Replaces: 1.0.1 Build 2, which SideStore rejected with `SideSign.Archive.Error 1`.
- Verification: Xcode Release Archive completed and the IPA payload, version, architecture and unsigned state were checked. Physical-device installation is delegated to the release tester.

See [the 1.0.2 release notes](../Documentation/Release-1.0.2.md) for details.

## 1.0.0 (Build 1)

- Created: 14 September 2026
- Package: `WrapPin-1.0.0-build1.ipa`
- Build: optimized unsigned Release, arm64 iPhone executable
- Requires: iOS 27.0 or later
- Xcode: 27.0 (`27A266a`)
- Distribution: unsigned IPA for SideStore or another user-side signing tool
- SHA-256: `de371230f51cf16f2309926bc5c504eb67dbdd3640ca30b35d02aedc741f19d6`
- Verified: native iPhone and Apple Silicon simulator bridge builds, localization coverage, failure classification, unsigned Release build, IPA payload integrity, version identity, privacy manifest and legal resources.
- Remaining acceptance: install the final 1.0.0 IPA on a physical iPhone before announcing it as fully released.

See [the 1.0.0 release notes](../Documentation/Release-1.0.0.md) for details.

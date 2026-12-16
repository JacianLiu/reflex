# Reflex

Reflex maps external macOS HID buttons to keyboard shortcuts and can switch the default microphone when a compatible DJI Mic Mini series USB receiver reports that its transmitters are unavailable.

[简体中文](README.md) · [Architecture and migration](docs/architecture.md) · [Feature parity](docs/feature-parity.md) · [Hardware acceptance](docs/acceptance.md)

## Install

Requires macOS 14 or later. Releases use a single Universal DMG for Apple silicon and Intel Macs. Open the downloaded DMG or the local `dist/Reflex.dmg`, drag **Reflex** into **Applications**, and launch it. Ad-hoc signed local and preview builds are not notarized. If macOS blocks a trusted local copy, use **System Settings → Privacy & Security → Open Anyway** after trying to launch it. Installations or rebuilds with a different signature may require granting input permissions again. [GitHub Releases](https://github.com/JacianLiu/reflex/releases)

To build from source, install Swift 6 and the macOS SDK, Rust with Cargo, and Python 3. Cargo fetches locked dependencies at build time. The installed app includes the native Helper.

```bash
swift test --disable-xctest
cargo test --workspace --locked
./build.sh
scripts/make-dmg.sh
```

The output is `dist/Reflex.app` and `dist/Reflex.dmg`. Use `./build.sh --install` to replace and launch Reflex. It checks the signing identity before replacing an existing installation. Builds target the host architecture by default. Set `ARCHS="arm64 x86_64"` and install both Rust target libraries for a Universal build. `SWIFT_BIN` can point to a separate Swift toolchain if the system SwiftPM is broken. [Keep permissions across upgrades](docs/release.md#keep-macos-permissions-across-upgrades) · [Release](docs/release.md)

### Update with your local certificate

If your installed copy uses the `Reflex Local Signing` identity in Keychain, run these commands from the repository root to update the source, sign the app, and install it. If your certificate has a different name, set `SIGN_IDENTITY` to the identity you originally used.

```bash
git pull --ff-only
REFLEX_LOCAL_SIGNING=1 SIGN_IDENTITY='Reflex Local Signing' ./build.sh --install
```

Run `security find-identity -v -p codesigning` to list local identities. Keep the original certificate and private key. The installer stops if the signing identities are incompatible. Replacing the installed app with the GitHub preview switches it back to ad-hoc signing. [Certificate setup and first migration](docs/release.md#keep-macos-permissions-across-upgrades)

## Interface language

Reflex starts in Simplified Chinese. To switch to English, open **设置 → 通用 → 界面 → 语言** (**Settings → General → Interface → Language**) and choose **English**. The window and menu bar update immediately. Reflex remembers your choice across launches. macOS permission screens and some system dialog controls follow the system language.

## Map an external button

1. Grant **Input Monitoring** to learn external buttons and **Accessibility** to send shortcuts. Relaunch after a new grant if macOS asks.
2. Click **Add Button**, then press the external control. The new button starts with a **Single** gesture. Click **Set Shortcut** to record its shortcut. To record a lone modifier, press and release it. To record Right Option + Backslash, hold the right Option key and press Backslash.
3. Open **Add Gesture** next to the button name and choose Double, Triple, or another available gesture. Each rule appears under that button with its own shortcut, action and switch. **Tap** sends a press and release. **Toggle** holds the shortcut until the same gesture runs again. **Mirror Hold** follows a compatible button's down/up lifecycle. **Sequence** runs shortcuts with the delays you record under **After release**.
4. Choose **Rule Settings…** from a gesture row for an app Bundle ID, a voice preset, custom fallback, or subsequent shortcuts. App-specific rules take priority, then matching global rules apply. The first activation captures the app and resolved action. Subsequent actions require the same app to remain focused. Record Return explicitly if the workflow calls for submitting after a delay.

A single-only mapping runs as soon as Reflex receives the release. With Double or Triple enabled, each release restarts the window for the next press. The default is 200 ms, adjustable from 10 to 800 ms in 10 ms steps in **Settings → General → Button timing**. The highest configured count runs as soon as its last press completes. Unassigned counts have no action. General HID long press is 500 ms. DJI Link buttons handle pairing in hardware, and Double or Triple requires macOS to receive every short press. Use Toggle for push-to-talk with two separate short presses. **OpenLess Example** adds bindings only to unused global gesture slots.

To keep Double and reduce the Single wait, try 150 or 200 ms in **Rule Settings… → Multi-press window for this button**. This applies to all gestures on that button, with options down to 10 ms. The window measures the gap between presses, not guaranteed end-to-end latency; a very short window may recognize a normal human double press as two singles. OpenLess 2.0.4 also gives standalone Right Option a 150 ms grace period to distinguish it from a key combination. To skip this extra wait, choose Toggle and a custom combination in OpenLess, then map **Single → Tap** to that combination in Reflex. [OpenLess 2.0.4 hotkey implementation](https://github.com/Open-Less/openless/blob/v2.0.4-tauri/openless-all/app/crates/openless-core/src/hotkey_interpreter.rs)

If two matching interfaces appear for an upgraded or unidentifiable device, use **Rebind Button** with only the intended device connected. Physical reports vary across devices. An external keyboard or other interface macOS cannot seize can still send the original key. Some Bluetooth page turners report short pulses regardless of how long you hold their buttons. Choose the matching report mode in **Rule Settings…**.

### Headset buttons and device recognition

When you connect a compatible headset, Reflex shows it at the top of the main window. Choose an entry under **Detected buttons** or **Headset buttons**, or select **Add All**. Reflex creates **Single → Tap** rules and leaves the shortcuts blank for you to record. A 3.5 mm jack may offer Play/Pause, Volume + and Volume −. Check which buttons your headset actually reports to macOS. Use **Add Button** and press the physical control if you don't see it in the list.

When a USB or Bluetooth device reconnects, Reflex uses its saved mappings. Headsets of the same model can have separate rules when macOS exposes distinct serial numbers or Bluetooth device identifiers. Without an individual ID, USB mappings can follow the port. Analog 3.5 mm headsets share their jack's mappings. See **Settings → Devices** to check how Reflex recognizes an interface.

## Configure DJI audio

Open **Settings → Microphone** to see the current macOS default input. It updates with system changes even when automatic switching is off.

1. Connect a compatible USB receiver and open **Settings → Devices**. TX1 and TX2 show their link state and battery, such as "Connected · Good". The menu bar menu shows the link and a battery symbol on one line, and lists TX1 and TX2 separately when both are connected. A compatible v1 stream supplies link state only.
2. Choose the receiver's Core Audio input. Select **Last selected input** to use the non-DJI input chosen while Reflex was running, or choose a specific fallback. Reflex uses the built-in microphone if the remembered input is unavailable. Your existing fixed fallback settings carry forward.
3. Turn on and confirm **Automatically switch the system default input**. This feature is off by default. Once enabled, one available transmitter keeps DJI active. If all are charging, offline, or the receiver is unplugged, Reflex falls back. A monitor fault falls back only if Reflex owns the DJI selection. A system input change you make manually pauses automatic switching until a receiver availability change or until you select **Resume Automatic Switching**.
4. Choose **System Default** in OpenLess if it should follow Reflex. Applications with a fixed input or an already open stream can handle device changes differently.

With automatic switching enabled, Reflex reselects DJI if macOS promotes a newly plugged-in headset while DJI remains available. The headset remains available for output, and this connection leaves the remembered fallback intact. If you manually select a system input after the device has connected, Reflex pauses automatic takeover until DJI availability changes or you select **Resume Automatic Switching**. A selection made immediately after insertion is treated as part of the connection.

Hardware monitoring can be switched off independently. This disables transmitter disconnect protection while the receiver remains plugged in. **Emergency Stop** in the Reflex menu pauses mappings, cancels pending actions and releases virtual keys when Accessibility is granted. If the process is forcibly killed or permission is revoked, release cannot be guaranteed. Reopen Reflex and restore the relevant permission if needed.

## Troubleshooting

- **The input control is never detected.** Check Input Monitoring, then confirm the device sends a Consumer Control, Telephony, or supported Keyboard HID report. Switch to USB to isolate a Bluetooth report issue.
- **One press still changes volume or types a character.** Check both permissions and the interface warning. Some external interfaces operate in listen-only mode. Consumer interfaces Reflex can seize pass through the original known media actions for unmapped buttons.
- **A combination does not trigger OpenLess.** Verify that OpenLess has saved the same recording shortcut and modifier sides as Reflex. Try the combination directly on the Mac keyboard first. If it works there but fails from DJI, check the Reflex mapping and incoming HID events.
- **DJI monitoring reports an access error.** Close competing vendor-control software, reconnect the receiver, or toggle monitoring. USB vendor monitoring and audio capture use separate interfaces. Bluetooth-direct operation can produce HID buttons without USB status.
- **The default input did not change.** Check the current input, target and reason in **Settings → Devices**. Select an available fallback and confirm the pair. Reflex changes the default input only.
- **Need a device report.** Use **Settings → Diagnostics → Scan USB Devices**, select a composite audio device and start a read-only vendor capture. Add event markers, review redacted JSON, then save locally. Unknown binary fields can still carry identifiers. Logs are bounded and can be cleared under **Diagnostics**. They live at `~/Library/Logs/Reflex.log`.

The app has no default menu bar icon. Enable it in the footer for quick pause and DJI state. Open Reflex again from Spotlight or Launchpad to bring back settings. Public updates require a maintainer feed with a trusted release key. Core functions work offline.

Reflex is based on VibeKey, with protocol attribution in [Third-party notices](THIRD_PARTY_NOTICES.md). [MIT license](LICENSE).

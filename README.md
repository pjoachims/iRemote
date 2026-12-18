<p align="center">
  <img src="assets/logo.jpg" alt="iRemote Logo" width="128" style="border-radius: 28px;" />
</p>

<h1 align="center">iRemote</h1>

<p align="center">
  <strong>Turn your iPhone into a wireless one-handed air-mouse, multi-touch trackpad, voice dictation trigger, customizable shortcut deck, and drawing tablet for any computer — with zero desktop drivers.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-SwiftUI%20%2B%20CoreMotion-0ea5e9?style=flat-square&logo=apple&logoColor=white" alt="iOS SwiftUI" />
  <img src="https://img.shields.io/badge/Hardware-ESP32--S3%20USB%20HID-f97316?style=flat-square&logo=espressif&logoColor=white" alt="ESP32-S3" />
  <img src="https://img.shields.io/badge/Transport-BLE%20%E2%86%92%20USB--C-22d3ee?style=flat-square&logo=bluetooth&logoColor=white" alt="BLE to USB-C" />
  <img src="https://img.shields.io/badge/Desktop-macOS%20%7C%20Windows%20%7C%20Linux-22c55e?style=flat-square" alt="Cross-Platform" />
</p>

<p align="center">
  <img src="assets/hero.jpg" alt="iRemote wireless iPhone air-mouse controlling a MacBook via ESP32-S3 USB-C bridge" width="100%" />
</p>

---

## Why iRemote?

Most phone-remote apps require installing a background daemon over Wi-Fi on every machine you touch. **iRemote** uses an inexpensive **$5 ESP32-S3** plugged into USB-C as a **true hardware BLE-to-USB Composite HID bridge**:

- **Zero drivers, zero desktop software** — your Mac, Windows PC, Linux box, or Smart TV sees a native USB mouse, keyboard, media controller, and absolute digitizer pen.
- **Move between machines in 2 seconds** — unplug the ESP32-S3 from one laptop, plug it into another, and your iPhone auto-reconnects over BLE.
- **Built for real one-handed pacing** — wave your phone to aim, flick to omni-scroll, pull corners for instant macros & push-to-talk voice dictation, or open your real iOS keyboard for live typing.

---

## The Air Motion Super-Pad

<p align="center">
  <img src="assets/overview.jpg" alt="iRemote Air Motion Super-Pad gesture overview" width="100%" />
</p>

### Precision Air Mouse Physics
- **1€ Anti-Tremor Filter (Adaptive Low-Pass):** Heavily dampens natural 8–12 Hz hand jitter during tiny slow corrections while opening wide on fast wrist sweeps for zero lag.
- **Radial Soft Deadzone & Dynamic Gain Curve:** Smooth C¹ fade-in with low slow-speed gain (`~0.30×`) for pixel accuracy and high sweep gain (`~1.75×`) to cross wide displays in one wrist flick.
- **Precision (`Fine`) Mode:** Tap **`Fine`** to drop to `0.25×` gain (adjustable `0.15×–0.50×`) for tiny UI targets.
- **Gravity-Projected Yaw:** Aims identically whether you hold the phone flat like a remote or upright in your hand.

### Multi-Touch Gestures Inside the Main Pad
| Gesture | Action |
| :--- | :--- |
| **Hold still & wave** | 60 Hz Air Motion cursor aiming *(locks until lift so thumb drift never hijacks you)* |
| **1-finger tap** | Left Click *(single crisp light haptic)* |
| **2-finger tap** | Right Click *(distinct double-tick haptic + indigo flash)* |
| **Double-tap & hold** | One-handed **Left Click-and-Drag** while aiming with gyro |
| **Hold Aim + 2nd-finger tap** | Zero-jitter **Precision Left Click** without dropping Aim |
| **1-thumb flick / 2-finger pan** | 2D **Omni-Scroll (`↑ ↓ ← →`)** with 60 Hz flick inertia |
| **2-finger pinch in / out** | Zoom In / Out (`⌘ + / ⌘ −`, `⌃ + Scroll`, or `⌘ + Scroll`) |

### 2-Stage Corner Pulls & L-Bends (12 Customizable Actions)
Touch any of the **4 outer corners** and either pull **diagonally inward** or slide along an adjacent edge to its **midpoint waypoint** *(haptic click + live glowing guide)* and bend inward toward the center:

| Corner ("Home") | Direct Diagonal | Edge Bend 1 | Edge Bend 2 |
| :--- | :--- | :--- | :--- |
| **Top-Left — History** | `↘` **Esc** | `↓ →` **Undo (`⌘Z`)** | `→ ↓` **Redo (`⌘⇧Z`)** |
| **Top-Right — Clipboard** | `↙` **+ Note (`⌥C`)** | `← ↓` **Copy (`⌘C`)** | `↓ ←` **Paste (`⌘V`)** |
| **Bottom-Left — Voice & Agents** | `↗` **🎙 Dictate (`⌥Space`, Push-to-Talk)** | `↑ →` **`⌃ Enter`** | `→ ↑` **`⌥ M`** |
| **Bottom-Right — Confirm** | `↖` **Enter (`↵`)** | *(customizable)* | *(customizable)* |

> Every single corner and L-bend supports custom labels, `⌘ ⌥ ⌃ ⇧` modifiers, any HID key, enable/disable toggles, and **Hold while armed (Push-to-Talk)** right in Edit Mode.

---

## More Built-In Power Features

- **Dictation Trigger + Swipe-to-Cancel Auto-Enter:** Dedicated hold-to-talk hotkey (`⌥ Space` for macOS dictation tools like Handy) with a `0.25s` accidental-brush guard and an Auto-Enter countdown bar — tap anywhere to send `↵` immediately or swipe away to cancel.
- **Live Native iOS Keyboard (`⌨`):** Pops up your real iOS keyboard directly over the app and streams every keystroke, `⌫` Backspace, and `↵` Return live over BLE, with a quick-access bar for `⌘C`, `⌘V`, `⌘A`, `⌘Z`, `Esc`, `Tab`, and arrow keys.
- **12×20 Paint-to-Place Spatial Grid & Decks:** Enter **Edit Mode**, drag across any cells to paint a widget's exact footprint, pick from a grouped Widget Library (Shortcuts, Multi-Step Macro Sequences, Trackpad, Scroll Rails, Media Keys, Text Macros, or Saved Presets), switch between decks, and Import/Export full configs as JSON.
- **Split Top Rail:** Always-visible **`Esc`** + instant toggle between Quick Actions (`Note ⌥C`) and hybrid **tap-to-latch / hold-momentary** modifiers (`⌘ ⌃ ⌥ ⇧`).
- **Full-Screen Drawing Mode (`✎`):** Mini-Excalidraw sketching surface sending **1:1 Absolute USB HID Digitizer Stylus** coordinates (`0..32767`) so macOS mouse acceleration never warps your strokes — with live (`0s`) or delayed (`1.0s–2.5s`) replay, pan & zoom, and synced `⌘Z` undo.
- **OLED Battery Saver:** True `#000000` black mode + zero-interference **Auto-Dim When Idle** (`10s–60s`) that snaps brightness back the instant your thumb touches the screen.

---

## Architecture

```text
iPhone (SwiftUI + CoreMotion + CoreBluetooth)
   │  60 Hz 1€-filtered gyro, multi-touch gestures, custom 12×20 widget decks
   │  Compact binary GATT packets over Bluetooth Low Energy
   ▼
ESP32-S3 (plugged into native USB-OTG port)
   │  TinyUSB Composite HID Device:
   │   • Report 1 — Keyboard (raw modifiers + HID usage codes + ASCII text)
   │   • Report 2 — Relative Mouse (dx/dy + vertical wheel + horizontal pan + buttons)
   │   • Report 4 — Consumer Control (Play/Pause, Next/Prev, Volume, Mute)
   │   • Report 8 — Absolute Digitizer / Pen Stylus (0..32767 for Draw Mode)
   ▼
Any Desktop (macOS / Windows / Linux / Smart TV — zero drivers required)
```

### Project Layout

```text
├── assets/                          # Logo & README visuals
├── firmware/
│   ├── air_remote/air_remote.ino    # ESP32-S3 firmware (Arduino-ESP32 4.0+ <BLE.h> + TinyUSB HID)
│   └── flash.sh                     # One-command compile & flash script
└── ios/
    ├── AirRemote/                   # SwiftUI app source (BLE, 1€ Motion, Spatial Grid, Draw Mode)
    ├── project.yml                  # XcodeGen project specification
    ├── AirRemote.xcodeproj/         # Generated Xcode project
    └── deploy.sh                    # CLI build, install & launch script via xcodebuild + devicectl
```

---

## Quick Start

### 1. Hardware Needed
- An **ESP32-S3** board with native USB-OTG (e.g., ESP32-S3 DevKitC / SuperMini / Feather / Qt Py) + a USB-C data cable.
- An **iPhone** running iOS 16.0+.

> [!IMPORTANT]
> On dual-port ESP32-S3 boards (labeled **`UART`** and **`USB` / `OTG`**), plug the USB-C cable into the native **`USB` / `OTG`** port — the `UART` serial bridge port cannot enumerate as a USB HID mouse/keyboard.

### 2. Flash the ESP32-S3 Firmware

Requires [`arduino-cli`](https://arduino.github.io/arduino-cli/) with the `esp32:esp32` core (`4.0.0+`):

```bash
./firmware/flash.sh
```

Or compile & upload manually:

```bash
arduino-cli compile \
  --fqbn esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=huge_app \
  firmware/air_remote

arduino-cli upload \
  -p /dev/cu.usbmodem101 \
  --fqbn esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=huge_app \
  firmware/air_remote
```

*(If your board doesn't enter bootloader mode automatically on the first flash, hold `BOOT`, tap `RST`, release `BOOT`, and run `arduino-cli upload` again.)*

**USB CDC Serial Self-Test (`115200` baud):**
- `ping` — prints BLE connection status & packet counter
- `wiggle` — moves the desktop cursor in a tiny square to verify USB HID mouse output
- `release` — releases all keys, mouse buttons, and stylus tip

### 3. Build & Install the iOS App

**Via Xcode:**
1. Open `ios/AirRemote.xcodeproj` in Xcode *(or regenerate via `cd ios && xcodegen generate`)*.
2. Select the `AirRemote` target → **Signing & Capabilities** → choose your Apple Developer Team (and bundle ID if needed).
3. Connect your iPhone and press **Run (`⌘R`)**.
4. Allow Bluetooth access when prompted — iRemote connects automatically to **`AirRemote-S3`**.

**Via CLI (USB or Wi-Fi paired iPhone):**
```bash
./ios/deploy.sh
```

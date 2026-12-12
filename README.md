# iRemote (AirRemote)

Turn your iPhone into a wireless one-handed air-mouse, multi-touch trackpad, dictation trigger, shortcut deck, and drawing tablet for any desktop (macOS, Windows, Linux, or Smart TVs) using an **ESP32-S3** as a zero-driver BLE-to-USB HID bridge.

## Architecture

```
iPhone (AirRemote SwiftUI iOS App)
   │  CoreMotion (gyro) + Multi-Touch Super-Pad + Customizable 12×20 Spatial Grid
   │  Bluetooth Low Energy (GATT binary protocol)
   ▼
ESP32-S3 (USB-C native USB-OTG port)
   │  TinyUSB Composite HID:
   │  • Relative Mouse (move + vertical wheel + horizontal pan + buttons)
   │  • Absolute Digitizer / Stylus (0..32767 for 1:1 Draw Mode)
   │  • Keyboard (raw modifiers + HID usages + text typing)
   │  • Consumer Control (media & volume keys)
   ▼
Desktop (macOS / Windows / Linux — zero drivers required)
```

## Key Features

- **All-in-One Air Motion Super-Pad:**
  - **Hold & wave** for 60Hz gravity-compensated gyro cursor aiming (`Air Lock` toggle included).
  - **Quick tap** for jitter-free Left Click.
  - **1-Thumb Omni-Scroll (`↑ ↓ ← →`)** with 2D 60Hz flick inertia directly on the main pad.
  - **2-Finger Pinch-to-Zoom** (`⌘ + / ⌘ −`, `⌃ + Scroll`, or `⌘ + Scroll`) & **2-Finger Pan**.
  - **Diagonal Corner Flicks** (`↖ Esc`, `↗ + Note ⌥C`, customizable in Edit Mode).
  - **Integrated Record / Handy Trigger** (`⌥ Space`) with 0.2s hold guard and tap-to-send / swipe-to-cancel Auto-Enter countdown.
  - Optional right-edge Vertical Scroll rail & bottom Horizontal Scroll + Left/Right Click bar.
- **12×20 Paint-to-Place Spatial Grid & Widget Library:**
  - Multiple switchable decks (`Review`, `Herdr`, `Custom`), drag-to-place/move/resize widgets, Multi-Step Macro Sequences, reusable My Saved Widgets, and JSON Import/Export.
- **Split Top Rail:** Always-visible `Esc` + quick toggle between Quick Actions (`Note ⌥C`) and hybrid tap-to-latch / hold-momentary modifiers (`⌘ ⌃ ⌥ ⇧`).
- **Full-Screen Drawing Mode:** Mini-Excalidraw canvas with 1:1 absolute USB HID digitizer pen coordinates, live (`0s`) or delayed (`1.0s–2.5s`) stroke replay, pan & zoom, and synced Undo (`⌘Z`).

## Project Layout

- `firmware/air_remote/air_remote.ino` — ESP32-S3 firmware (ESP32 Arduino 4.0+ unified `<BLE.h>` + TinyUSB Composite HID + USB CDC serial debug console).
- `firmware/flash.sh` — Compile & flash helper for ESP32-S3.
- `ios/AirRemote/` — SwiftUI + CoreMotion + CoreBluetooth iOS app.
- `ios/project.yml` & `ios/AirRemote.xcodeproj` — XcodeGen spec and Xcode project.
- `ios/deploy.sh` — Build, install, and launch script for physical iPhone via `xcodebuild` + `xcrun devicectl`.

## Flashing the ESP32-S3

```bash
./firmware/flash.sh
```

Or manually with `arduino-cli`:

```bash
arduino-cli compile \
  --fqbn esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=huge_app \
  firmware/air_remote

arduino-cli upload \
  -p /dev/cu.usbmodem101 \
  --fqbn esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=huge_app \
  firmware/air_remote
```

*(If upload fails to auto-reset into bootloader mode, hold `BOOT`, tap `RST`, release `BOOT`, then re-run `arduino-cli upload`.)*

### Quick Serial Self-Test

Connect at `115200` baud to the ESP32-S3 USB CDC serial port and send:
- `ping` — prints BLE connection status and packet count
- `wiggle` — moves the desktop cursor in a tiny square to verify USB HID mouse output
- `release` — releases all mouse buttons, pen tip, and keys

## Building & Running the iOS App

1. Open `ios/AirRemote.xcodeproj` in Xcode (or regenerate via `cd ios && xcodegen generate`).
2. Select the `AirRemote` target → **Signing & Capabilities** → pick your Apple Developer Team.
3. Connect your iPhone and press **Run (⌘R)** (or use `./ios/deploy.sh`).
4. Allow Bluetooth permission when prompted — the app automatically connects to `AirRemote-S3`.

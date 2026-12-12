#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SKETCH_DIR="$SCRIPT_DIR/air_remote"
FQBN="esp32:esp32:esp32s3:USBMode=default,CDCOnBoot=cdc,PartitionScheme=huge_app"

PORT="${1:-}"
if [ -z "$PORT" ]; then
  PORT=$(ls /dev/cu.usbmodem* 2>/dev/null | head -n 1 || true)
fi

if [ -z "$PORT" ]; then
  echo "No /dev/cu.usbmodem* port found. Pass the port explicitly: ./flash.sh /dev/cu.usbmodem..."
  exit 1
fi

echo "Compiling $SKETCH_DIR for $FQBN..."
arduino-cli compile --fqbn "$FQBN" "$SKETCH_DIR"

echo "Flashing to $PORT..."
arduino-cli upload -p "$PORT" --fqbn "$FQBN" "$SKETCH_DIR"

echo "Done! Board should reboot as AirRemote-S3 Bridge (USB HID + BLE)."

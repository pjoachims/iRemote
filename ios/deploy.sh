#!/bin/bash
# Build + install + launch AirRemote on a paired iPhone (USB or Wi-Fi).
# Usage: ios/deploy.sh [device-name-substring]
set -euo pipefail
cd "$(dirname "$0")"
xcodegen -q

MATCH="${1:-}"
DEV=$(xcrun devicectl list devices 2>/dev/null \
  | awk -v m="$MATCH" '/available \(paired\)|connected/ && /iPhone/ && index($0, m) { print $0; exit }' \
  | grep -oE '[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}')
[ -n "$DEV" ] || { echo "No available paired iPhone${MATCH:+ matching '$MATCH'}"; exit 1; }
UDID=$(xcrun devicectl device info details --device "$DEV" 2>/dev/null | awk '/udid:/ { print $NF; exit }')

echo "Deploying AirRemote to iPhone ($DEV / $UDID)..."
xcodebuild -project AirRemote.xcodeproj -scheme AirRemote -configuration Debug \
  -destination "id=$UDID" -derivedDataPath build -allowProvisioningUpdates build -quiet
xcrun devicectl device install app --device "$DEV" build/Build/Products/Debug-iphoneos/AirRemote.app
xcrun devicectl device process launch --terminate-existing --device "$DEV" com.airremote.ios
echo "Launched AirRemote on iPhone!"

#!/bin/sh
# Installs the companion app as a priv-app through Waydroid's system overlay.
# Run as root, then restart the Waydroid session.
set -eu

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APK="$ROOT/waydroid/bridge/build/WaydroidBridge.apk"
OVERLAY="${WAYDROID_OVERLAY:-/var/lib/waydroid/overlay}"

[ -f "$APK" ] || { echo "$APK is missing: run waydroid/bridge/build.sh first" >&2; exit 1; }

install -Dm644 "$APK" "$OVERLAY/system/priv-app/WaydroidBridge/WaydroidBridge.apk"
for f in etc/permissions/privapp-permissions-id.waydro.bridge.xml etc/sysconfig/id.waydro.bridge.xml; do
    install -Dm644 "$ROOT/waydroid/bridge/overlay/system/$f" "$OVERLAY/system/$f"
done
echo "Installed into $OVERLAY; restart the Waydroid session to pick it up."

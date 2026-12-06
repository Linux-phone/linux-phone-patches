#!/bin/sh
# Copies this modified Waydroid (companion app included) and (optionally) Android
# images to a postmarketOS phone, then runs pmos-install.sh there.
#
#   dev/deploy-pmos.sh [user@phone] [dir with system.img and vendor.img | download]
#
# Default target: user@172.16.42.1, the phone over the USB cable network.
# Images are arm64 images (see PLAN, "transférer les images"); they are copied
# once and only needed for the first install or an image update.
# "download" makes the phone download the images itself (about 1 GB).
# BUNDLE_ONLY=1 builds the bundle and stops (no network).
# WAYDROID_SRC=<dir> deploys another Waydroid checkout (e.g. a git worktree of
# an upstream branch) instead of ./waydroid.
set -eu

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
TARGET="${1:-user@172.16.42.1}"
IMAGES="${2:-}"
SRC="$(cd "${WAYDROID_SRC:-$ROOT/waydroid}" && pwd)"
[ -f "$SRC/waydroid.py" ] || { echo "$SRC is not a Waydroid checkout" >&2; exit 1; }
# Companion app, part of the Waydroid tree (bridge/); upstream branches have none
APK="$SRC/bridge/build/WaydroidBridge.apk"

if [ -f "$SRC/bridge/build.sh" ]; then
    "$SRC/bridge/build.sh" >/dev/null   # cheap, and never ships a stale app
fi
if [ -n "$IMAGES" ] && [ "$IMAGES" != download ]; then
    for img in system.img vendor.img; do
        [ -f "$IMAGES/$img" ] || { echo "$IMAGES/$img is missing" >&2; exit 1; }
    done
fi

STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
B="$STAGE/waydroid-appsupport"
mkdir -p "$B"

# Working tree, uncommitted changes included
mkdir -p "$B/waydroid"
tar -C "$SRC" -cf - --exclude=.git --exclude=__pycache__ --exclude='*.pyc' \
    waydroid.py tools data | tar -C "$B/waydroid" -xf -
# Waydroid installs the app into the overlay itself (tools/helpers/bridge_app.py)
if [ -f "$APK" ]; then
    mkdir -p "$B/waydroid/bridge/build"
    cp "$APK" "$B/waydroid/bridge/build/"
    cp -r "$SRC/bridge/overlay" "$B/waydroid/bridge/"
fi
# microG, when fetched (waydroid/microg/fetch.sh); installed by tools/helpers/microg.py
if [ -f "$SRC/microg/build/system/microg-version" ]; then
    mkdir -p "$B/waydroid/microg/build"
    cp -r "$SRC/microg/build/system" "$B/waydroid/microg/build/"
    echo "microG $(cat "$SRC/microg/build/system/microg-version")"
fi
echo "Waydroid from $SRC ($(git -C "$SRC" rev-parse --abbrev-ref HEAD 2>/dev/null || echo '?'))"
cp "$ROOT/dev/pmos-install.sh" "$B/"

ARCHIVE="$STAGE/waydroid-appsupport.tar.gz"
tar -C "$STAGE" -czf "$ARCHIVE" waydroid-appsupport
echo "bundle: $(du -h "$ARCHIVE" | cut -f1)"

if [ "${BUNDLE_ONLY:-0}" = 1 ]; then
    cp "$ARCHIVE" "$ROOT/dev/"
    echo "written to $ROOT/dev/waydroid-appsupport.tar.gz"
    exit 0
fi

echo "copying to $TARGET"
scp "$ARCHIVE" "$TARGET:waydroid-appsupport.tar.gz"
IMAGES_ARG=""
if [ "$IMAGES" = download ]; then
    IMAGES_ARG=download
elif [ -n "$IMAGES" ]; then
    echo "copying images (about 1 GB, a few minutes over USB)"
    ssh "$TARGET" 'mkdir -p waydroid-images'
    scp "$IMAGES/system.img" "$IMAGES/vendor.img" "$TARGET:waydroid-images/"
    IMAGES_ARG='"$HOME/waydroid-images"'
fi

# -t: sudo asks for the phone user's password
ssh -t "$TARGET" "rm -rf waydroid-appsupport && tar -xzf waydroid-appsupport.tar.gz && \
    sudo sh waydroid-appsupport/pmos-install.sh \"\$HOME/waydroid-appsupport\" $IMAGES_ARG"

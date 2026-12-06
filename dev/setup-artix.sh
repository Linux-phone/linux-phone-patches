#!/bin/sh
# Development setup for an Artix/OpenRC machine: runs Waydroid straight from
# this checkout. Run as root. Safe to re-run.
#
# Note: /usr/bin/waydroid becomes a symlink into the checkout, so root executes
# code from a user-writable directory. Fine for a dev machine, not for a phone.
set -eu

[ "$(id -u)" = 0 ] || { echo "run as root" >&2; exit 1; }

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WD="$ROOT/waydroid"

ln -sfn "$WD/waydroid.py" /usr/bin/waydroid
install -Dm644 "$WD/dbus/id.waydro.Container.conf" /usr/share/dbus-1/system.d/id.waydro.Container.conf
install -Dm644 "$WD/dbus/id.waydro.Container.policy" /usr/share/polkit-1/actions/id.waydro.Container.policy
install -Dm755 "$WD/openrc/waydroid-container" /etc/init.d/waydroid-container
rc-service dbus reload || true

if [ ! -f /var/lib/waydroid/waydroid.cfg ]; then
    # Downloads the official LineageOS system and vendor images (about 1 GB).
    waydroid init
fi

"$ROOT/dev/install-bridge.sh" || echo "companion app not installed yet (build it first)"

rc-service waydroid-container restart
echo "Container service started; log: /var/log/waydroid-container.log"

#!/bin/sh
# Installs this modified Waydroid and its companion app on postmarketOS.
# Runs on the phone, as root, from an unpacked bundle made by deploy-pmos.sh:
#
#   sudo sh pmos-install.sh <bundle dir> [<dir with system.img and vendor.img> | download]
#
# "download" lets Waydroid fetch the images itself (about 1 GB).
#
# The distribution's waydroid package stays installed: it provides the
# dependencies, the D-Bus/polkit files and the systemd unit. This script only
# points the unit and the `waydroid` command at the modified code.
# Safe to re-run; `--uninstall` reverts to the distribution's Waydroid.
set -eu

[ "$(id -u)" = 0 ] || { echo "run as root (sudo)" >&2; exit 1; }

UNIT=waydroid-container.service
DROPIN_DIR=/etc/systemd/system/$UNIT.d
DROPIN=$DROPIN_DIR/appsupport.conf
CMD_LINK=/usr/local/bin/waydroid
IMAGES_DIR=/etc/waydroid-extra/images
OVERLAY=/var/lib/waydroid/overlay
NFT_RULES=/etc/nftables.d/50_waydroid.nft

# /opt may be read-only on an immutable image; /var never is
if mkdir -p /opt 2>/dev/null && [ -w /opt ]; then
    DEST=/opt/waydroid-appsupport
else
    DEST=/var/lib/waydroid-appsupport
fi

say() { printf '\n==> %s\n' "$*"; }

if [ "${1:-}" = "--uninstall" ]; then
    say "Reverting to the distribution's Waydroid"
    rm -f "$DROPIN" "$CMD_LINK" "$NFT_RULES"
    rmdir "$DROPIN_DIR" 2>/dev/null || true
    rm -rf "$OVERLAY/system/priv-app/WaydroidBridge" \
        "$OVERLAY/system/etc/permissions/privapp-permissions-id.waydro.bridge.xml" \
        "$OVERLAY/system/etc/sysconfig/id.waydro.bridge.xml" \
        "$OVERLAY/system/priv-app/GmsCore" "$OVERLAY/system/priv-app/FakeStore" \
        "$OVERLAY/system/app/GsfProxy" \
        "$OVERLAY/system/etc/microg.xml" \
        "$OVERLAY"/system/etc/*/*com.google.android.gms.xml \
        "$OVERLAY"/system/etc/*/*com.android.vending.xml \
        /var/lib/waydroid/microg-installed.json
    rm -rf /opt/waydroid-appsupport /var/lib/waydroid-appsupport
    systemctl daemon-reload
    systemctl try-restart "$UNIT"
    echo "Done. Images in $IMAGES_DIR and Android data in /var/lib/waydroid are kept."
    exit 0
fi

BUNDLE="$(cd "${1:?usage: $0 <bundle dir> [images dir] | --uninstall}" && pwd)"
IMAGES_SRC="${2:-}"
DOWNLOAD=0
if [ "$IMAGES_SRC" = download ]; then
    DOWNLOAD=1
    IMAGES_SRC=""
fi
[ -f "$BUNDLE/waydroid/waydroid.py" ] || { echo "$BUNDLE is not a bundle from deploy-pmos.sh" >&2; exit 1; }

say "Checking the kernel"
if grep -qw binder /proc/filesystems; then
    echo "binderfs: ok"
else
    echo "WARNING: no binder filesystem in this kernel (CONFIG_ANDROID_BINDERFS); Waydroid cannot start." >&2
fi

# Duranium (immutable): /usr is read-only and Waydroid comes as a system
# extension instead of an apk package
if touch /usr/lib/.waydroid-appsupport-test 2>/dev/null; then
    rm -f /usr/lib/.waydroid-appsupport-test
    IMMUTABLE=0
else
    IMMUTABLE=1
fi

say "Checking the distribution's Waydroid (dependencies, unit, D-Bus files)"
if [ -f "/usr/lib/systemd/system/$UNIT" ]; then
    echo "already installed"
elif [ "$IMMUTABLE" = 1 ]; then
    echo "Waydroid is not available: enable Duranium's Waydroid system extension first." >&2
    exit 1
else
    apk add waydroid
fi

say "Installing the modified Waydroid into $DEST"
rm -rf "$DEST.new"
cp -a "$BUNDLE/waydroid" "$DEST.new"
# The upstream network script defaults to iptables; postmarketOS ships nftables
if ! command -v iptables >/dev/null && command -v nft >/dev/null; then
    sed -i '/LXC_USE_NFT=/ s/false/true/' "$DEST.new/data/scripts/waydroid-net.sh"
    echo "network script switched to nftables"
fi
rm -rf "$DEST"
mv "$DEST.new" "$DEST"
chmod 755 "$DEST/waydroid.py"

if [ "$IMMUTABLE" = 0 ] && mkdir -p "$(dirname "$CMD_LINK")" && ln -sfn "$DEST/waydroid.py" "$CMD_LINK"; then
    echo "command: $CMD_LINK"
else
    # The container service still runs the modified code (unit override below),
    # but the session must be started with it for the bridge and MPRIS to work.
    echo "WARNING: /usr is read-only, the 'waydroid' command stays the distribution's." >&2
    echo "         Start sessions with: $DEST/waydroid.py session start" >&2
fi

mkdir -p "$DROPIN_DIR"
cat > "$DROPIN" <<EOF
# Installed by pmos-install.sh (Waydroid with AppSupport features)
[Service]
ExecStart=
ExecStart=$DEST/waydroid.py container start
EOF
systemctl daemon-reload
echo "unit override: $DROPIN"

if [ -n "$IMAGES_SRC" ]; then
    say "Installing Android images from $IMAGES_SRC"
    for img in system.img vendor.img; do
        [ -f "$IMAGES_SRC/$img" ] || { echo "$IMAGES_SRC/$img is missing" >&2; exit 1; }
    done
    mkdir -p "$IMAGES_DIR"
    mv "$IMAGES_SRC/system.img" "$IMAGES_SRC/vendor.img" "$IMAGES_DIR/"
    ls -lh "$IMAGES_DIR"
fi

say "Initialising Waydroid"
systemctl stop "$UNIT" 2>/dev/null || true
if [ -f /var/lib/waydroid/waydroid.cfg ] && [ -z "$IMAGES_SRC" ] && [ "$DOWNLOAD" = 0 ]; then
    echo "already initialised (pass an images directory to re-initialise with new images)"
elif [ -f "$IMAGES_DIR/system.img" ] && [ -f "$IMAGES_DIR/vendor.img" ]; then
    # Uses the images above; nothing is downloaded
    "$DEST/waydroid.py" init -f
elif [ "$DOWNLOAD" = 1 ]; then
    echo "Downloading the Android images (about 1 GB)"
    "$DEST/waydroid.py" init -f
else
    echo "No images in $IMAGES_DIR: 'waydroid init' would download about 1 GB." >&2
    echo "Re-run with an images directory, or with 'download' to fetch them." >&2
    exit 1
fi

# The companion app (waydroid/bridge) is copied into the overlay by Waydroid
# itself when the container starts.

# postmarketOS's firewall (table inet filter) drops input and forwarded
# traffic by default. Waydroid's own accept rules live in other tables, and an
# accept there does not override a drop here, so Android gets neither DHCP nor
# Internet. Open waydroid0 in the distribution's table.
if [ -d /etc/nftables.d ] && command -v nft >/dev/null; then
    say "Opening the firewall for Android (waydroid0)"
    cat > "$NFT_RULES" <<'NFT'
# Waydroid: DHCP and DNS from the container, and its routed traffic
table inet filter {
	chain input {
		iifname "waydroid0" udp dport { 53, 67 } accept
		iifname "waydroid0" tcp dport 53 accept
	}
	chain forward {
		iifname "waydroid0" accept
		oifname "waydroid0" accept
	}
}
NFT
    echo "rules: $NFT_RULES (loaded at boot with the others)"
    # Load now without restarting nftables, which would flush Waydroid's NAT
    if nft list chain inet filter input >/dev/null 2>&1 &&
       ! nft list chain inet filter input | grep -q waydroid0; then
        nft -f "$NFT_RULES"
    fi
fi

say "Starting the container service"
systemctl enable "$UNIT" >/dev/null 2>&1 || true
systemctl restart "$UNIT"
systemctl --no-pager --lines=0 status "$UNIT" | head -5

cat <<EOF

Installed. Next, as your normal user (not root):
  waydroid session stop        # if a session from the old version is running
  waydroid session start
Check the companion app reached the host: the session output must show
  "Bridge: ping from companion app: ... MEDIA_CONTENT_CONTROL=granted"
To go back to the distribution's Waydroid:  sudo sh $0 --uninstall
EOF

#!/bin/bash
# Install the video decoder for the GPU kernel of jh7110-gpu-ubuntu-24.04:
#
#   sudo ./install.sh [build directory]        (default: ~/jh7110-video-build of the sudo user)
#
# - driver:      /lib/modules/<GPU kernel>/updates/jh7110-video/wave5.ko
# - firmware:    /lib/firmware/cnm/wave511_dec_fw.bin (downloaded from StarFive, checksum-checked)
# - device tree: the decoder is added to the one in /boot/gpu; the old file is kept next to it
# Undo with: sudo ./uninstall.sh
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/sources.sh"
[ "$(id -u)" = 0 ] || { echo "Run this with sudo."; exit 1; }
USERHOME=$(getent passwd "${SUDO_USER:-root}" | cut -d: -f6)
WORK=${1:-$USERHOME/jh7110-video-build}
KVER=$(cat "$BOOT/version" 2>/dev/null || true)
if [ -z "$KVER" ] || [ ! -d "/lib/modules/$KVER" ] || [ ! -f "$BOOT/$DTB" ]; then
  echo "No GPU kernel in $BOOT. Install jh7110-gpu-ubuntu-24.04 first."; exit 1
fi
if [ ! -f "$WORK/wave5.ko" ] || [ ! -f "$WORK/jh7110-video.dtbo" ]; then
  echo "Nothing built in $WORK: run ./build.sh first (without sudo)."; exit 1
fi
BUILT=$(modinfo -F vermagic "$WORK/wave5.ko" | cut -d' ' -f1)
[ "$BUILT" = "$KVER" ] || { echo "The driver is for $BUILT, but the GPU kernel is $KVER: run ./build.sh again."; exit 1; }
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# Everything that can fail is done before anything is changed
echo "== firmware"
download "$FW_URL" "$TMP/$FW_NAME" "$FW_SHA256"
echo "== device tree"
if fdtget "$BOOT/$DTB" "$NODE" compatible >/dev/null 2>&1; then
  echo "the decoder is already in $BOOT/$DTB"
else
  fdtoverlay -i "$BOOT/$DTB" -o "$TMP/$DTB" "$WORK/jh7110-video.dtbo"
  fdtget "$TMP/$DTB" "$NODE" compatible
fi

install -D -m644 "$TMP/$FW_NAME" "/lib/firmware/cnm/$FW_NAME"
install -D -m644 "$WORK/wave5.ko" "/lib/modules/$KVER/updates/jh7110-video/wave5.ko"
depmod -a "$KVER"
if [ -f "$TMP/$DTB" ]; then
  cp -p "$BOOT/$DTB" "$BOOT/$DTB.before-video"
  cp "$TMP/$DTB" "$BOOT/$DTB.new"
  sync "$BOOT/$DTB.new"
  mv "$BOOT/$DTB.new" "$BOOT/$DTB"
  sha256sum < "$BOOT/$DTB" > "$BOOT/$DTB.video-sha256"
fi
sync
echo
echo "Installed for $KVER. The decoder is there after the next start of the GPU kernel:"
echo "sudo poweroff, then unplug and replug the power (a warm reboot may not find the SD card)."
echo "INSTALL DONE"

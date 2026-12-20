#!/bin/bash
# Remove what install.sh added: the driver, its firmware and the decoder in the GPU kernel's device
# tree. The kernels and everything else stay as they are.
#
#   sudo ./uninstall.sh
set -euo pipefail
. "$(cd "$(dirname "$0")" && pwd)/sources.sh"
[ "$(id -u)" = 0 ] || { echo "Run this with sudo."; exit 1; }
KVER=$(cat "$BOOT/version" 2>/dev/null || true)

if [ -f "$BOOT/$DTB" ] && fdtget "$BOOT/$DTB" "$NODE" compatible >/dev/null 2>&1; then
  if [ -f "$BOOT/$DTB.before-video" ] && [ "$(sha256sum < "$BOOT/$DTB")" = "$(cat "$BOOT/$DTB.video-sha256" 2>/dev/null)" ]; then
    echo "== putting the old device tree back"
    mv "$BOOT/$DTB.before-video" "$BOOT/$DTB"
  else
    # The file has changed since install.sh: only take the decoder out of it
    echo "== removing the decoder from the device tree"
    cp "$BOOT/$DTB" "$BOOT/$DTB.new"
    fdtput -r "$BOOT/$DTB.new" "$NODE"
    mv "$BOOT/$DTB.new" "$BOOT/$DTB"
  fi
fi
rm -f "$BOOT/$DTB.before-video" "$BOOT/$DTB.video-sha256"

echo "== removing the driver and its firmware"
if [ -n "$KVER" ] && [ -d "/lib/modules/$KVER" ]; then
  rm -rf "/lib/modules/$KVER/updates/jh7110-video"
  rmdir "/lib/modules/$KVER/updates" 2>/dev/null || true
  depmod -a "$KVER"
fi
rm -f "/lib/firmware/cnm/$FW_NAME"
rmdir /lib/firmware/cnm 2>/dev/null || true
echo "The decoder is gone after the next start (sudo poweroff, then unplug and replug the power)."
echo "UNINSTALL DONE"

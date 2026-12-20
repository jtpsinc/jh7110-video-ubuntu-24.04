#!/bin/bash
# Build the video decoder driver and its device tree overlay for the GPU kernel of
# jh7110-gpu-ubuntu-24.04. Runs on the board, as a normal user (no sudo), in about a minute.
# The kernel itself is not rebuilt.
#
# Settings (environment variables):
#   KVER   kernel version to build for (default: the one installed in /boot/gpu)
#   KDIR   its build files (default: /lib/modules/$KVER/build, or else the linux-headers package
#          that build-kernel.sh of the GPU project made, unpacked into $WORK)
#   DEBS   where that package is (default ~/jh7110-gpu-build)
#   WORK   build directory (default ~/jh7110-video-build)
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/sources.sh"
WORK=${WORK:-$HOME/jh7110-video-build}
DEBS=${DEBS:-$HOME/jh7110-gpu-build}
KVER=${KVER:-$(cat "$BOOT/version" 2>/dev/null || true)}
[ -n "$KVER" ] || { echo "No GPU kernel in $BOOT. Install jh7110-gpu-ubuntu-24.04 first."; exit 1; }
missing=""
for t in make gcc cpp dtc fdtoverlay fdtget; do command -v "$t" >/dev/null || missing="$missing $t"; done
[ -z "$missing" ] || { echo "Missing tools:$missing. Run: sudo apt-get install build-essential device-tree-compiler"; exit 1; }
mkdir -p "$WORK"

KDIR=${KDIR:-/lib/modules/$KVER/build}
if [ ! -f "$KDIR/Module.symvers" ]; then
  DEB=$( (ls -v "$DEBS/linux-headers-${KVER}"_*_riscv64.deb 2>/dev/null || true) | tail -n 1)
  [ -n "$DEB" ] || { echo "No build files for $KVER: neither $KDIR nor linux-headers-${KVER}_*.deb in $DEBS."; exit 1; }
  echo "== unpacking $(basename "$DEB")"
  rm -rf "$WORK/headers"
  dpkg-deb -x "$DEB" "$WORK/headers"
  KDIR=$WORK/headers/usr/src/linux-headers-$KVER
fi

echo "== building the driver for $KVER"
rm -rf "$WORK/driver"
cp -r "$HERE/driver" "$WORK/driver"
make -C "$KDIR" M="$WORK/driver" CONFIG_VIDEO_WAVE_VPU=m modules
cp "$WORK/driver/wave5.ko" "$WORK/wave5.ko"
strip --strip-debug "$WORK/wave5.ko"
[ "$(modinfo -F vermagic "$WORK/wave5.ko" | cut -d' ' -f1)" = "$KVER" ] || { echo "The driver was built for another kernel version."; exit 1; }

echo "== building the device tree overlay"
cpp -nostdinc -undef -x assembler-with-cpp -I "$KDIR/include" "$HERE/jh7110-video.dtso" "$WORK/jh7110-video.dts"
dtc -@ -Wno-interrupts_property -I dts -O dtb -o "$WORK/jh7110-video.dtbo" "$WORK/jh7110-video.dts"
if [ -f "$BOOT/$DTB" ] && ! fdtget "$BOOT/$DTB" "$NODE" compatible >/dev/null 2>&1; then
  fdtoverlay -i "$BOOT/$DTB" -o "$WORK/test.dtb" "$WORK/jh7110-video.dtbo"
  fdtget "$WORK/test.dtb" "$NODE" compatible
fi
echo "BUILD DONE: now run  sudo ./install.sh"

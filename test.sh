#!/bin/bash
# Check the video decoder: makes short test videos, decodes each one with the processor and with the
# hardware, and compares every picture. Takes a few minutes, mostly for making the videos. No sudo.
#
#   ./test.sh [folder for the test videos]     (default: a temporary one, deleted at the end)
set -euo pipefail
DEV=$(ls -d /sys/bus/platform/devices/130a0000.video-codec/video4linux/video* 2>/dev/null | head -n 1 || true)
if [ -z "$DEV" ]; then
  echo "No video decoder. Is the GPU kernel running ($(uname -r)), and was install.sh run?"; exit 1
fi
DEV=/dev/$(basename "$DEV")
if [ ! -r "$DEV" ] || [ ! -w "$DEV" ]; then
  echo "You may not use $DEV. Log in on the board's desktop, or add yourself to the group 'video':"
  echo "  sudo usermod -aG video $USER     (then log in again)"; exit 1
fi
command -v ffmpeg >/dev/null || { echo "ffmpeg is missing. Run: sudo apt-get install ffmpeg"; exit 1; }
if [ $# -gt 0 ]; then
  DIR=$1; mkdir -p "$DIR"
else
  DIR=$(mktemp -d); trap 'rm -rf "$DIR"' EXIT
fi

# pictures <ffmpeg input options ...>: one checksum per decoded picture
pictures() { timeout -k 2 60 ffmpeg -nostdin -v error "$@" -fps_mode passthrough -pix_fmt yuv420p -f framemd5 - | grep -v '^#' | awk '{print $NF}'; }

echo "decoder: $(cat "/sys/class/video4linux/$(basename "$DEV")/name") ($DEV)"
bad=0
for t in "h264 libx264 1280x720" "h264 libx264 1920x1080" "hevc libx265 1280x720" "hevc libx265 1920x1080"; do
  read -r codec encoder size <<< "$t"
  f=$DIR/$codec-$size.mp4
  opts=(); [ "$encoder" = libx264 ] || opts=(-x265-params log-level=error)
  [ -s "$f" ] || ffmpeg -nostdin -v error -y -f lavfi -i "testsrc2=size=$size:rate=30" -frames:v 60 \
    -pix_fmt yuv420p -c:v "$encoder" -preset veryfast "${opts[@]}" "$f"
  cpu=$(pictures -i "$f")
  hw=$(pictures -c:v "${codec}_v4l2m2m" -i "$f" || true)
  n=$(wc -l <<< "$cpu")
  # Only the last pictures, so ffmpeg is faster than the decoder: it then keeps them until it has them all
  end=$(pictures -c:v "${codec}_v4l2m2m" -i "$f" -vf "select=gte(n\,$((n - 18)))" || true)
  if [ "$cpu" != "$hw" ]; then
    echo "$codec $size: WRONG, $(diff <(echo "$cpu") <(echo "$hw") | grep -c '^<' || true) of $n pictures differ"; bad=1
  elif [ "$(tail -n 18 <<< "$cpu")" != "$end" ]; then
    echo "$codec $size: WRONG, the end of the video doesn't come out right at full speed"; bad=1
  else
    echo "$codec $size: OK, all $n pictures are the same as the processor's"
  fi
done
if [ "$bad" = 0 ]; then echo "TEST PASSED"; else echo "TEST FAILED (see: journalctl -k -b | grep vdec)"; exit 1; fi

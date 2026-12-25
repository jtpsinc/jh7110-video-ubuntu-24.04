# Hardware video decoding for the VisionFive 2 with Ubuntu 24.04

The StarFive JH7110 has a hardware video decoder, a Chips&Media **Wave511** for H.264 and H.265, but
mainline Linux has no driver for it: the mainline `wave5` driver only supports the Wave521C in
Texas Instruments chips. This project makes that driver work with the JH7110 and installs it for
the GPU kernel from [jh7110-gpu-ubuntu-24.04](https://github.com/jtpsinc/jh7110-gpu-ubuntu-24.04):

- the **driver** (`wave5.ko`), built on the board in about a minute. The kernel itself isn't rebuilt.
- a **device tree overlay** that adds the decoder to the GPU kernel's device tree.
- the decoder's **firmware**, downloaded from StarFive and checksum-checked.

The decoder then is a normal V4L2 device that GStreamer, ffmpeg and mpv from Ubuntu's own packages
can use.

> **Experimental.** The driver changes are not in mainline Linux and were tested on one board.
> **To watch videos, install [jh7110-smooth-video-ubuntu-24.04](https://github.com/jtpsinc/jh7110-smooth-video-ubuntu-24.04)
> too.** With this project alone, decoding is fast but showing the pictures is not: a video in a
> desktop window is limited to about 18 pictures per second at 720p and 9 at 1080p. See
> [Showing video](#showing-video).

## Status

Tested on a VisionFive 2 **v1.3B** (8 GB) with Ubuntu 24.04.5 and the GPU kernel 7.4.0-rc7-jh7110gpu.
"Correct" means that every picture is identical, bit by bit, to the one ffmpeg decodes on the
processor.

| | |
|---|---|
| H.264, 8 bit | ✅ 720p and 1080p correct |
| H.265 (HEVC), 8 bit | ✅ 1080p and 2160p correct; 2160p needs a lot of memory, see [Known problems](#known-problems) |
| H.265, 10 bit | ✅ 1080p; the pictures come out as 8 bit, with the two lowest bits cut off |
| Jumping in a video (GStreamer) | ✅ 120 of 120 random jumps show the right pictures |
| Size changes in the middle of a video | ✅ with GStreamer; ffmpeg and mpv hang, see [Known problems](#known-problems) |
| Two videos at the same time, a busy processor, a player that is killed | ✅ all pictures correct |
| Power saving | ✅ the decoder's clocks and power domain are off when no video is open |
| Encoding | ❌ the Wave511 can't encode |
| Other formats (VP9, AV1, MPEG-2 …) | ❌ not supported by this hardware, the processor decodes them as before |

### Speed

Pictures per second with ffmpeg 6.1, as fast as it can, with the decoded pictures thrown away. The
test videos have 3 to 5 Mbit/s.

| Video | Hardware | Processor (all 4 cores) |
|---|---|---|
| H.264 720p | 379 | 83 |
| H.264 1080p | 202 | 40 |
| H.265 1080p | 270 | 38 |
| H.265 1080p, 10 bit | 165 | 31 |
| H.265 2160p | 55 | 10 |

Processor use while decoding at the normal speed of 30 pictures per second (100% is one core):

| Video | Hardware | Processor |
|---|---|---|
| H.264 720p | 12% | 123% |
| H.264 1080p | 19% | 270% |
| H.265 1080p | 15% | 284% |
| H.265 1080p, 10 bit | 17% | 367% |

## How to use it

Your user needs access to the decoder's device: either log in on the board's desktop, or join the
`video` group (`sudo usermod -aG video $USER`, then log in again).

```sh
sudo apt install ffmpeg mpv gstreamer1.0-tools gstreamer1.0-x \
    gstreamer1.0-plugins-good gstreamer1.0-plugins-bad

# convert or analyse a video: ffmpeg uses the hardware when you name the decoder
ffmpeg -c:v h264_v4l2m2m -i input.mp4 …
ffmpeg -c:v hevc_v4l2m2m -i input.mp4 …

# play a video
mpv --hwdec=v4l2m2m-copy video.mp4

# GStreamer: v4l2h264dec and v4l2h265dec
gst-launch-1.0 filesrc location=video.mp4 ! qtdemux ! h264parse ! v4l2h264dec ! \
    video/x-raw,format=NV12 ! videoconvert ! xvimagesink
```

## Showing video

**For smooth playback, install
[jh7110-smooth-video-ubuntu-24.04](https://github.com/jtpsinc/jh7110-smooth-video-ubuntu-24.04)**:
it makes the display controller's own video plane usable, which takes the decoder's pictures as they
are. 1080p then plays at 30 and 60 pictures per second and 4K at 30. The rest of this section is about
this project without it.

The JH7110's display driver in this kernel only accepts RGB pictures, and the decoder only makes
YUV ones (NV12, I420 …). So every picture has to be converted and copied before it is on the screen,
and that takes much longer than decoding it:

| GStreamer, H.264, as fast as it can | 720p | 1080p |
|---|---|---|
| decoding only | 262 per second | 130 per second |
| in a window (`xvimagesink`) | 18 | 9 |
| in a window, through OpenGL on the GPU (`glimagesink`) | at most 5 | at most 2 |

Without the desktop (`mpv --vo=drm`) it isn't faster either.

By itself, the decoder is good for uses that don't show every picture: converting videos, taking
pictures out of them, or watching camera streams with software that analyses them.

## What was changed in the driver

[`driver/`](driver) is the complete `wave5` driver from Linux v7.4-rc7 with the changes below.
[`patches/`](patches) has the same changes as separate kernel patches. Most of them fix faults that
aren't specific to the JH7110.

| Patch | What it does |
|---|---|
| 0001, 0003 | describe the JH7110's decoder in the device tree (the overlay has the same node) |
| 0002 | support the Wave511: its private SRAM, its clocks and resets, and sleeping and waking without losing its state |
| 0004 | start power management before programs can open the device |
| 0005 | take a picture's timestamp from its own data, so two pictures never get the same one |
| 0006 | keep the pictures in cached memory. Copying them out is 4 to 5 times as fast |
| 0007 | never ask the decoder for a picture when there is no data for one. This damaged pictures that were being decoded, and the end of a video could come out in the wrong order |
| 0008 | fix a kernel crash when a player jumps or closes while data is being copied, and decoders that got stuck after a jump |
| 0009 | finish the current picture before a jump. The first new picture was lost otherwise, and all pictures up to the next keyframe were wrong |
| 0010 | need no more free picture buffers at the end of a video than there are pictures left to decode. ffmpeg often hung there |
| 0011 | offer at most 31 picture buffers. With 32, decoding never started |

The decoder doesn't see the processor's caches. The driver handles that with uncached memory, which
only the **GPU kernel** can provide on this processor (`ERRATA_SIFIVE_XPBMTUC`). That is why this
project doesn't work with the HDMI kernel.

## Requirements

- VisionFive 2 **v1.3B** with Ubuntu 24.04 and the GPU kernel from
  [jh7110-gpu-ubuntu-24.04](https://github.com/jtpsinc/jh7110-gpu-ubuntu-24.04), installed and
  running
- the GPU kernel's `linux-headers-7.4.0-rc7-jh7110gpu_*.deb`, which that project's `build-kernel.sh`
  leaves in `~/jh7110-gpu-build`
- `sudo apt install build-essential device-tree-compiler curl`

## Build and install

```sh
git clone https://github.com/jtpsinc/jh7110-video-ubuntu-24.04.git
cd jh7110-video-ubuntu-24.04
./build.sh             # about a minute, without sudo
sudo ./install.sh
sudo poweroff          # then unplug and replug the power
```

[`install.sh`](install.sh) puts the driver in `/lib/modules/7.4.0-rc7-jh7110gpu/updates/jh7110-video`
and the firmware in `/lib/firmware/cnm`, and adds the decoder to the device tree in `/boot/gpu`. The
old device tree is kept next to it as `….dtb.before-video`. Nothing else changes; the HDMI kernel
and Ubuntu's own kernel stay as they are.

Then check it:

```sh
./test.sh
```

It makes four short videos, decodes them with the processor and with the hardware, and compares every
picture. It should end with `TEST PASSED` after about two minutes.

- **After reinstalling the GPU kernel**, run `build.sh` and `sudo ./install.sh` again: the GPU project
  installs its own device tree, without the decoder.
- **Remove it:** `sudo ./uninstall.sh`, then power-cycle.
- If the board doesn't start any more, choose the HDMI kernel in the GRUB menu (on the serial console)
  and run `sudo ./uninstall.sh` there.

## Known problems

- **mpv shows old pictures for a moment after a jump.** ffmpeg's `v4l2m2m` decoder, which mpv uses,
  doesn't tell the driver about the jump. GStreamer does and shows the right pictures.
- **ffmpeg and mpv hang when the picture size changes** in the middle of a video: ffmpeg 6.1 waits for
  pictures that it is still holding itself. Stop the player with `kill -9`; the decoder goes on
  working. GStreamer handles these videos.
- **One 2160p video with ffmpeg takes nearly all of the 512 MiB** that this kernel has for the screen
  and videos, so a second one fails with `Cannot allocate memory`. With
  `-num_capture_buffers 10 -num_output_buffers 4` before `-c:v hevc_v4l2m2m` it takes about 300 MiB.
- **mpv stands still on videos with 16 reference pictures.** It then holds pictures that the decoder is
  waiting for: ffmpeg's usual 20 buffers aren't enough. `--vd-lavc-o=num_capture_buffers=28` helps, up
  to 1080p.
- Killing a player while a video is starting can leave a kernel warning from
  `__alloc_frozen_pages_noprof`, and so can running out of that memory. It is harmless: the next
  video decodes as usual.
- `module verification failed … tainting kernel` in the kernel log is normal for a driver that was
  built separately from the kernel.

## Notes

- Use a **power cycle** rather than `reboot` on the VisionFive 2: a warm reset after Linux has used the
  SD card often fails in the boot ROM.
- A separate experiment for this board: [jh7110-fifth-core-ubuntu-24.04](https://github.com/jtpsinc/jh7110-fifth-core-ubuntu-24.04)
  runs a small program on the JH7110's fifth core, a SiFive S7, next to Linux.
- Another one: [jh7110-sixth-core-ubuntu-24.04](https://github.com/jtpsinc/jh7110-sixth-core-ubuntu-24.04)
  runs a small program on the sixth core, a 32-bit SiFive E24.
- The firmware is closed-source and made by Chips&Media. It isn't part of this repository;
  `install.sh` downloads it from
  [StarFive's buildroot repository](https://github.com/starfive-tech/buildroot/tree/8c06ed2f3e5811f27537b9613891f0111364d2d1/package/starfive/wave511).

## Credits

- **Chips&Media**, **Collabora** and **Texas Instruments** for the `wave5` driver in mainline Linux.
- **StarFive** for the JH7110's own decoder driver and device tree, which showed how the Wave511 is
  wired up, and for the firmware.
- The GPU kernel's credits apply here too, see
  [jh7110-gpu-ubuntu-24.04](https://github.com/jtpsinc/jh7110-gpu-ubuntu-24.04#credits).

## License

GPL-2.0, like the other projects. The files in `driver/` keep their own license (GPL-2.0 or
BSD-3-Clause), and so does the firmware.

# What this project downloads, pinned. Sourced by the other scripts.

# The decoder's firmware: a closed binary from Chips&Media, published by StarFive. It is not part of
# this repository; install.sh downloads it from StarFive's and checks it.
FW_NAME=wave511_dec_fw.bin
FW_COMMIT=8c06ed2f3e5811f27537b9613891f0111364d2d1
FW_URL=https://raw.githubusercontent.com/starfive-tech/buildroot/$FW_COMMIT/package/starfive/wave511/$FW_NAME
FW_SHA256=398eb201cf4d6c5050856de5660764a743b8879a69b8684d12aadb556409b79c

# Where the GPU kernel of jh7110-gpu-ubuntu-24.04 lives, and the decoder in its device tree
BOOT=/boot/gpu
DTB=jh7110-starfive-visionfive-2-v1.3b.dtb
NODE=/soc/video-codec@130a0000

# download <url> <file> <sha256>: download unless already there, then check the checksum
download() {
  if [ ! -f "$2" ]; then
    curl -fsSL --retry 3 -o "$2.part" "$1" || { echo "download failed: $1"; rm -f "$2.part"; exit 1; }
    mv "$2.part" "$2"
  fi
  echo "$3  $2" | sha256sum -c --quiet - || { echo "checksum mismatch: $2 (from $1)"; rm -f "$2"; exit 1; }
}

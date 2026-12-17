#!/usr/bin/env bash
# Verify standard (redistributable) firmware inside the rootfs and make
# plain .bin files available. Standard firmware comes from Ubuntu apt
# packages (linux-firmware-qualcomm-wireless / -graphics) installed by
# build-rootfs.sh -- no unpinned curl downloads.
#
# Custom blobs (ath10k board-2.bin, a530_zap.mbn, venus.mbn) are
# proprietary and are NEVER fetched or packaged here; first boot
# extracts them from the device's own modem partition
# (overlay op3t-firmware-extract).
set -euo pipefail
cd "$(dirname "$0")/.."

ROOTFS="${1:?usage: fetch-firmware.sh <rootfs-dir>}"
FW="$ROOTFS/usr/lib/firmware"
ATH="$FW/ath10k/QCA6174/hw3.0"

# Decompress any .zst firmware to plain .bin: the kernel may not have
# FW_LOADER_COMPRESS_ZSTD, and plain files work either way.
if command -v zstd >/dev/null 2>&1; then
  find "$FW" -name '*.zst' -print0 | while IFS= read -r -d '' f; do
    zstd -dq -f -o "${f%.zst}" "$f" || true
  done
fi

fail=0
for f in firmware-6.bin board.bin; do
  if [ -s "$ATH/$f" ]; then
    echo "firmware ok: ath10k/QCA6174/hw3.0/$f"
  else
    echo "ERROR: missing standard firmware ath10k/QCA6174/hw3.0/$f" >&2
    echo "       (linux-firmware-qualcomm-wireless not installed?)" >&2
    fail=1
  fi
done
# Generic board-2 is only a fallback until first-boot extraction
# installs the device-specific one; warn, do not fail.
if [ -s "$ATH/board-2.bin" ]; then
  echo "firmware ok: ath10k/QCA6174/hw3.0/board-2.bin (generic fallback)"
else
  echo "WARN: no generic board-2.bin; WiFi waits for first-boot extraction" >&2
fi
for f in qcom/a530_pfp.fw qcom/a530_pm4.fw qcom/a530v3_gpmu.fw2; do
  if [ -s "$FW/$f" ]; then
    echo "firmware ok: $f"
  else
    echo "WARN: missing GPU standard firmware $f (linux-firmware-qualcomm-graphics?)" >&2
  fi
done
[ "$fail" -eq 0 ] || exit 1
ls -lh "$ATH"

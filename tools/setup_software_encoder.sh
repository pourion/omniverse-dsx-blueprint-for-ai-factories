#!/usr/bin/env bash
# Install the OpenH264 software video encoder for Kit livestreaming on GPUs
# without NVENC hardware (e.g. NVIDIA H100/H200/GH200).
#
# Kit's StreamSDK falls back to OpenH264 software encoding when NVENC is
# unavailable, but the codec library itself is not part of this repo: Cisco's
# OpenH264 binary license requires each end user to download the binary from
# Cisco directly (https://www.openh264.org/BINARY_LICENSE.txt). This script
# fetches the exact version StreamSDK was built against and places it where
# StreamSDK's dlopen("libopenh264.so") can find it — next to
# libNvStreamServer.so, which has an $ORIGIN RUNPATH. (The OPENH264_DLL
# environment variable is not honored on Linux.)
#
# After running this, launch with:
#   STREAMSDK_USE_SOFTWARE_ENCODE=1 ./run_streaming.sh
# (run_streaming.sh sets this automatically when it detects an H100/H200/GH200.)

set -euo pipefail

# Must match the OpenH264 API version compiled into StreamSDK
# (omni.kit.livestream.webrtc 9.1.1 / Kit 109 was built against 2.3.1).
OPENH264_VERSION="2.3.1"
URL="http://ciscobinary.openh264.org/libopenh264-${OPENH264_VERSION}-linux64.7.so.bz2"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

shopt -s nullglob
DIRS=("$ROOT"/_build/*/release/extscache/omni.kit.livestream.webrtc-*/bin)
if [ ${#DIRS[@]} -eq 0 ]; then
    echo "ERROR: omni.kit.livestream.webrtc extension not found under _build/." >&2
    echo "Build the app first (./repo.sh build -r), then re-run this script." >&2
    exit 1
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "Downloading OpenH264 ${OPENH264_VERSION} from Cisco..."
curl -fsSL "$URL" -o "$TMP/libopenh264.so.bz2"
bunzip2 "$TMP/libopenh264.so.bz2"

for d in "${DIRS[@]}"; do
    cp "$TMP/libopenh264.so" "$d/libopenh264.so"
    echo "Installed $d/libopenh264.so"
done

echo
echo "Done. OpenH264 is licensed under Cisco's binary license:"
echo "  https://www.openh264.org/BINARY_LICENSE.txt"
echo "Launch streaming with: STREAMSDK_USE_SOFTWARE_ENCODE=1 ./run_streaming.sh"

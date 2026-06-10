#!/usr/bin/env bash
# Run Kit application with streaming enabled for local web development
#
# Usage:
#   ./run_streaming.sh
#   ./run_streaming.sh --/app/auto_load_usd=/path/to/scene.usd
#
# Environment variables:
#   USD_URL - Path to USD file to load (optional, has default)

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

cd "$SCRIPT_DIR"

# Build if not already built
if [ ! -d "_build" ]; then
    echo "Building Kit application first..."

    # 1. Initialize the kit-cae submodule
    echo "Initializing kit-cae submodule..."
    git submodule update --init --recursive

    # 2. Build kit-cae schemas
    echo "Building kit-cae schemas..."
    ./deps/kit-cae/repo.sh schema

    # 3. Build kit-cae extensions
    echo "Building kit-cae extensions..."
    ./deps/kit-cae/repo.sh build

    # 4. Precache extensions (must run after kit-cae is built)
    echo "Precaching extensions..."
    ./repo.sh build -u

    # 5. Build the DSX application
    echo "Building DSX application..."
    ./repo.sh build -r
fi

# DSX uses its own web UI, so the built-in chat widget window is not needed.
WIDGET_TOML="deps/kit-usd-agents/source/extensions/omni.ai.chat_usd.bundle/config/extension.toml"
if [ -f "$WIDGET_TOML" ]; then
    sed -i 's/"omni.ai.langchain.widget.core" = { version = "3.0.0" }/"omni.ai.langchain.widget.core" = { version = "3.0.0", optional = true }/' "$WIDGET_TOML"
fi

# Hopper datacenter GPUs (H100/H200/GH200) ship without NVENC hardware, so the
# livestream video encoder can never initialize and every WebRTC session dies
# with NV_ENC_ERR_UNSUPPORTED_DEVICE. StreamSDK can fall back to OpenH264
# software encoding instead; install the codec once with
# tools/setup_software_encoder.sh.
if [ -z "${STREAMSDK_USE_SOFTWARE_ENCODE:-}" ] && command -v nvidia-smi >/dev/null 2>&1; then
    GPU_NAME="$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -1)"
    case "$GPU_NAME" in
        *H100*|*H200*|*GH200*)
            echo "Detected $GPU_NAME (no NVENC hardware encoder) - enabling OpenH264 software encoding."
            echo "If streaming fails with VIDEO_ENCODER_INIT errors, run tools/setup_software_encoder.sh first."
            export STREAMSDK_USE_SOFTWARE_ENCODE=1
            ;;
    esac
fi

# Run the streaming version with no window
./repo.sh launch dsx_streaming.kit -- \
    --no-window \
    "$@"

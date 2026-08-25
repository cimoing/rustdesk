#!/usr/bin/env bash
# Idempotent Cloud Agent setup for the RustDesk (Sciter/desktop) build.
# Safe to run repeatedly: every step checks for existing state before doing work.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

export DEBIAN_FRONTEND=noninteractive

# 1. System packages (mirrors .github/workflows/ci.yml + Sciter/GUI runtime deps).
#    libstdc++-14-dev is required because the base image's default `cc`/`c++`
#    alternative is clang, which selects the gcc-14 toolchain directory.
sudo apt-get update
sudo apt-get install -y --no-install-recommends \
  clang cmake curl gcc git g++ make \
  libpam0g-dev libasound2-dev libunwind-dev \
  libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev \
  libgtk-3-dev libpulse-dev libva-dev libvdpau-dev \
  libxcb-randr0-dev libxcb-shape0-dev libxcb-xfixes0-dev \
  libxdo-dev libxfixes-dev nasm yasm wget ninja-build \
  zip unzip pkg-config libssl-dev libstdc++-14-dev

# 2. Rust toolchain (CI uses latest stable; some transitive test deps need it).
if ! command -v rustup >/dev/null 2>&1; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
fi
# shellcheck source=/dev/null
[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
rustup default stable

# 3. Git submodules (libs/hbb_common is required to compile).
git submodule update --init --recursive

# 4. vcpkg + native codec libraries (libvpx, libyuv, opus, aom).
export VCPKG_ROOT="${VCPKG_ROOT:-$HOME/vcpkg}"
export VCPKG_FORCE_SYSTEM_BINARIES=1
if [ ! -x "$VCPKG_ROOT/vcpkg" ]; then
  git clone https://github.com/microsoft/vcpkg "$VCPKG_ROOT"
  git -C "$VCPKG_ROOT" checkout 120deac3062162151622ca4860575a33844ba10b
  "$VCPKG_ROOT/bootstrap-vcpkg.sh" -disableMetrics
fi
# Run from the vcpkg root so the repo's vcpkg.json does not trigger manifest
# mode; we want a classic-mode install of just these codec libraries.
( cd "$VCPKG_ROOT" && ./vcpkg --disable-metrics install libvpx libyuv opus aom )

# Persist VCPKG_ROOT for interactive shells.
if ! grep -q "export VCPKG_ROOT=" "$HOME/.bashrc" 2>/dev/null; then
  echo "export VCPKG_ROOT=$VCPKG_ROOT" >> "$HOME/.bashrc"
fi

# 5. Sciter runtime library (loaded via dlopen next to the binary at runtime).
SCITER="$HOME/libsciter-gtk.so"
if [ ! -f "$SCITER" ]; then
  curl -sSL -o "$SCITER" \
    https://raw.githubusercontent.com/c-smile/sciter-sdk/master/bin.lnx/x64/libsciter-gtk.so
fi

# 6. Build the desktop (Sciter) variant and stage the Sciter library.
cargo build
mkdir -p target/debug target/release
cp -f "$SCITER" target/debug/
cp -f "$SCITER" target/release/

echo "RustDesk environment setup complete."

#!/bin/bash
set -e
cd "$(dirname "$0")"
case "$(uname -m)" in
  x86_64|amd64) ARCH="x86_64" ;;
  aarch64|arm64) ARCH="aarch64" ;;
  *)
    echo "Unsupported architecture: $(uname -m)" >&2
    exit 1
    ;;
esac
mkdir -p "bin/$ARCH"

echo "Compiling native PipeWire visualizer ($ARCH)..."
rustc -O src/visualizer.rs -o "bin/$ARCH/lumania-vis"

echo "Compiling native Wallpaper Color Engine ($ARCH)..."
rustc -O src/wallpaper_colors.rs -o "bin/$ARCH/lumania-colors"

echo "Compiling native System Status & Network Engine ($ARCH)..."
rustc -O src/status_backend.rs -o "bin/$ARCH/lumania-status"

echo "Compiling native GPUI Settings & Update App..."
cargo build --release --locked --manifest-path app/Cargo.toml
cp app/target/release/lumania-app bin/lumania-app-bin
chmod +x "bin/$ARCH/lumania-vis" "bin/$ARCH/lumania-colors" "bin/$ARCH/lumania-status" bin/lumania-app-bin

echo "Build complete: bin/$ARCH/lumania-vis, bin/$ARCH/lumania-colors, bin/$ARCH/lumania-status, and bin/lumania-app-bin"

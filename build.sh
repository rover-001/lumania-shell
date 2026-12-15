#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
case "$(uname -m)" in
  x86_64|amd64) ARCH="x86_64" ;;
  aarch64|arm64) ARCH="aarch64" ;;
  *)
    echo "Unsupported architecture: $(uname -m)" >&2
    exit 1
    ;;
esac

STAGE=$(mktemp -d "${TMPDIR:-/tmp}/lumania-build.XXXXXX")
trap 'rm -rf "$STAGE"' EXIT
mkdir -p "$STAGE/$ARCH"

echo "Staging native PipeWire visualizer ($ARCH)..."
rustc -O src/visualizer.rs -o "$STAGE/$ARCH/lumania-vis"

echo "Staging native Wallpaper Color Engine ($ARCH)..."
rustc -O src/wallpaper_colors.rs -o "$STAGE/$ARCH/lumania-colors"

echo "Staging native System Status & Network Engine ($ARCH)..."
rustc -O src/status_backend.rs -o "$STAGE/$ARCH/lumania-status"

echo "Staging native GPUI Settings & Update App..."
cargo build --release --locked --manifest-path app/Cargo.toml
cp app/target/release/lumania-app "$STAGE/lumania-app-bin"
chmod +x "$STAGE/$ARCH/lumania-vis" "$STAGE/$ARCH/lumania-colors" "$STAGE/$ARCH/lumania-status" "$STAGE/lumania-app-bin"

# Verify staged artifacts before modifying live bin/
for f in "$STAGE/$ARCH/lumania-vis" "$STAGE/$ARCH/lumania-colors" "$STAGE/$ARCH/lumania-status" "$STAGE/lumania-app-bin"; do
  test -x "$f"
done

# Atomically install staged artifacts into live bin/ only after all builds succeed
mkdir -p "bin/$ARCH"
mv -f "$STAGE/$ARCH/lumania-vis" "bin/$ARCH/lumania-vis"
mv -f "$STAGE/$ARCH/lumania-colors" "bin/$ARCH/lumania-colors"
mv -f "$STAGE/$ARCH/lumania-status" "bin/$ARCH/lumania-status"
mv -f "$STAGE/lumania-app-bin" bin/lumania-app-bin

echo "Build complete: bin/$ARCH/lumania-vis, bin/$ARCH/lumania-colors, bin/$ARCH/lumania-status, and bin/lumania-app-bin"

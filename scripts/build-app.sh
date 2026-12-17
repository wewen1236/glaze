#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Portable Cargo / Rust toolchain discovery:
# 1. Respect standard PATH / CARGO_HOME first (external open-source contributors).
# 2. Fall back to workspace-relative .local/cargo when present.
CARGO_EXTRA=()
if ! command -v cargo >/dev/null 2>&1; then
  for base in "$PWD/.local" "$PWD/../.local"; do
    if [[ -x "$base/cargo/bin/cargo" ]]; then
      export CARGO_HOME="${CARGO_HOME:-$base/cargo}"
      export RUSTUP_HOME="${RUSTUP_HOME:-$base/rustup}"
      export PATH="$CARGO_HOME/bin:$PATH"
      CARGO_EXTRA=(--offline)
      break
    fi
  done
fi

if ! command -v cargo >/dev/null 2>&1; then
  echo "error: cargo not found on PATH. Install Rust via https://rustup.rs/." >&2
  exit 1
fi

if [[ "${CARGO_OFFLINE:-0}" == "1" ]]; then
  CARGO_EXTRA=(--offline)
fi

# Portable Mihomo binary discovery:
# 1. Explicit MIHOMO_BIN / VERGE_GLASS_MIHOMO env var
# 2. Repo-local or parent .local/mihomo
# 3. mihomo on PATH
resolve_mihomo() {
  for cand in \
    "${MIHOMO_BIN:-}" \
    "${VERGE_GLASS_MIHOMO:-}" \
    "$PWD/.local/mihomo" \
    "$PWD/../.local/mihomo" \
    "$(command -v mihomo 2>/dev/null || true)"; do
    if [[ -n "$cand" && -f "$cand" ]]; then
      printf '%s\n' "$cand"
      return 0
    fi
  done
  return 1
}

MIHOMO_SRC="$(resolve_mihomo || true)"
if [[ -z "$MIHOMO_SRC" ]]; then
  echo "error: mihomo binary not found. Set MIHOMO_BIN=/path/to/mihomo or place it in .local/mihomo or PATH." >&2
  exit 1
fi

export MACOSX_DEPLOYMENT_TARGET=26.0
echo "==> Building Rust C-ABI staticlib (libverge_core.a)..."
(cd rust-core && cargo build --release "${CARGO_EXTRA[@]}")

app='dist/Verge Glass.app'
install -d "$app/Contents/MacOS" "$app/Contents/Resources"

echo "==> Compiling native macOS 26 SwiftUI shell..."
swiftc \
  -target arm64-apple-macosx26.0 \
  -O \
  -parse-as-library \
  -import-objc-header rust-core/include/verge_core.h \
  swift-app/Sources/*.swift \
  rust-core/target/release/libverge_core.a \
  -framework SwiftUI \
  -framework AppKit \
  -framework ServiceManagement \
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -framework Security \
  -framework SystemConfiguration \
  -framework CoreFoundation \
  -liconv \
  -lresolv \
  -o "$app/Contents/MacOS/VergeGlass"

install -m 0755 "$MIHOMO_SRC" "$app/Contents/MacOS/mihomo"

for lic in \
  "$(dirname "$MIHOMO_SRC")/Mihomo-LICENSE" \
  "$PWD/.local/Mihomo-LICENSE" \
  "$PWD/../.local/Mihomo-LICENSE"; do
  if [[ -f "$lic" ]]; then
    install -m 0644 "$lic" "$app/Contents/Resources/Mihomo-LICENSE"
    break
  fi
done

# Generate VergeGlass.icns directly from repo-bundled assets/app-icon.png
if [[ -f "assets/app-icon.png" ]] && command -v sips >/dev/null 2>&1 && command -v iconutil >/dev/null 2>&1; then
  icon_tmp="$(mktemp -d)"
  iconset="$icon_tmp/VergeGlass.iconset"
  mkdir -p "$iconset"
  for sz in 16 32 128 256 512; do
    sips -z "$sz" "$sz" assets/app-icon.png --out "$iconset/icon_${sz}x${sz}.png" >/dev/null
    sz2=$((sz * 2))
    sips -z "$sz2" "$sz2" assets/app-icon.png --out "$iconset/icon_${sz}x${sz}@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$app/Contents/Resources/VergeGlass.icns"
  rm -rf "$icon_tmp"
fi

cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>VergeGlass</string>
    <key>CFBundleIdentifier</key><string>local.verge-glass.client</string>
    <key>CFBundleName</key><string>Verge Glass</string>
    <key>CFBundleDisplayName</key><string>Verge Glass</string>
    <key>CFBundleIconFile</key><string>VergeGlass.icns</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
</dict>
</plist>
PLIST

plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app/Contents/MacOS/mihomo"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
echo "==> Built and verified: $app"

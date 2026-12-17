#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

export CARGO_HOME="${CARGO_HOME:-/Users/mac/Rust_Clash/.local/cargo}"
export RUSTUP_HOME="${RUSTUP_HOME:-/Users/mac/Rust_Clash/.local/rustup}"
export PATH="$CARGO_HOME/bin:$PATH"

export MACOSX_DEPLOYMENT_TARGET=26.0
echo "==> Building Rust C-ABI staticlib (libverge_core.a)..."
(cd rust-core && cargo build --release --offline)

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
  -framework ImageIO \
  -framework UniformTypeIdentifiers \
  -framework Security \
  -framework SystemConfiguration \
  -framework CoreFoundation \
  -liconv \
  -lresolv \
  -o "$app/Contents/MacOS/VergeGlass"

install -m 0755 /Users/mac/Rust_Clash/.local/mihomo "$app/Contents/MacOS/mihomo"
install -m 0644 /Users/mac/Rust_Clash/.local/Mihomo-LICENSE "$app/Contents/Resources/Mihomo-LICENSE"
if [[ -f "/Users/mac/Rust_Clash/dist/Rust Clash.app/Contents/Resources/RustClash.icns" ]]; then
  install -m 0644 "/Users/mac/Rust_Clash/dist/Rust Clash.app/Contents/Resources/RustClash.icns" "$app/Contents/Resources/VergeGlass.icns"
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

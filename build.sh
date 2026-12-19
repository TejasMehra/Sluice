#!/bin/bash
set -eu
cd "$(dirname "$0")"
pg="$(brew --prefix postgresql@17)"
mkdir -p build/Sluice.app/Contents/{MacOS,Resources}
cargo build --release --lib
swiftc -O -import-objc-header Mac/Bridge.h target/release/libsluice.a -I "$pg/include" -L "$pg/lib/postgresql" -lpq Mac/*.swift -o build/Sluice.app/Contents/MacOS/Sluice
contents=build/Sluice.app/Contents
cat > "$contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Sluice</string>
<key>CFBundleExecutable</key><string>Sluice</string>
<key>CFBundleIdentifier</key><string>com.tejasmehra.Sluice</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Sluice</string>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
mkdir -p build/Sluice.iconset
sips -s format png assets/mark.svg --out build/icon.png >/dev/null
for size in 16 32 128 256 512; do
  for scale in 1 2; do
    suffix=""
    if [ "$scale" = 2 ]; then suffix="@2x"; fi
    sips -Z "$((size*scale))" build/icon.png --out "build/Sluice.iconset/icon_${size}x${size}${suffix}.png" >/dev/null
  done
done
iconutil -c icns build/Sluice.iconset -o "$contents/Resources/Sluice.icns"
codesign --force --sign - build/Sluice.app

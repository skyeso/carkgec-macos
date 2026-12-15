#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app=build/Carkgec.app
bin="$app/Contents/MacOS/Carkgec"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" work/ModuleCache
swiftc -O -target "$(uname -m)-apple-macosx13.0" -module-cache-path work/ModuleCache \
  -framework AppKit -framework CoreGraphics -framework ApplicationServices -framework ServiceManagement \
  Sources/main.swift -o "$bin"
chmod +x "$bin"
cp Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - build/Carkgec.app
xattr -cr build/Carkgec.app

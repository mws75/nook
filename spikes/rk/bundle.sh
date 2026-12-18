#!/bin/zsh
# SwiftPM build -> signed .app, no Xcode project
set -e; cd "${0:a:h}"; swift build -c release --product FloorSpike 2>&1 | grep -E "error|warning: var|Build|Compiling" || true
B=$(swift build -c release --show-bin-path); A=out/FloorSpike.app; rm -rf $A; mkdir -p $A/Contents/{MacOS,Resources}
cp $B/FloorSpike $A/Contents/MacOS/; for b in $B/*.bundle(N); do cp -R $b $A/Contents/Resources/; done
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>FloorSpike</string><key>CFBundleIdentifier</key><string>local.spike.floor</string><key>CFBundleName</key><string>FloorSpike</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>1</string><key>LSMinimumSystemVersion</key><string>26.0</string><key>NSHighResolutionCapable</key><true/><key>NSPrincipalClass</key><string>NSApplication</string></dict></plist>
P
codesign --force --sign - $A; codesign --verify --strict $A && echo "bundle ok: $A"

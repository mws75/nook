#!/bin/zsh
# Builds build/Nook.app. Usage: scripts/build-app.sh [debug|release]
set -eo pipefail
cd "${0:a:h}/.."
C=${1:-release}; S=(--scratch-path ${NOOK_SCRATCH:-.build-app} -c $C)
[[ -n ${NOOK_DRIVER:-} ]] && S+=(-Xswiftc -DNOOK_DRIVER)
swift build $S --product NookApp
B=$(swift build $S --show-bin-path); A=${NOOK_OUT:-build/Nook.app}
rm -rf $A; mkdir -p $A/Contents/{MacOS,Resources}
cp $B/NookApp $A/Contents/MacOS/Nook
for b in $B/*.bundle(N); do cp -R $b $A/Contents/Resources/; done
[[ -f scripts/Nook.icns ]] && cp scripts/Nook.icns $A/Contents/Resources/
cat > $A/Contents/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Nook</string><key>CFBundleIdentifier</key><string>local.nook.app</string>
<key>CFBundleName</key><string>Nook</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleIconFile</key><string>Nook</string>
<key>CFBundleShortVersionString</key><string>0.1</string><key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string><key>NSHighResolutionCapable</key><true/><key>NSPrincipalClass</key><string>NSApplication</string>
<key>UTExportedTypeDeclarations</key><array><dict><key>UTTypeIdentifier</key><string>local.nook.project</string><key>UTTypeDescription</key><string>Nook Project</string>
<key>UTTypeConformsTo</key><array><string>com.apple.package</string></array><key>UTTypeTagSpecification</key><dict><key>public.filename-extension</key><array><string>nook</string></array></dict></dict></array>
<key>CFBundleDocumentTypes</key><array><dict><key>CFBundleTypeName</key><string>Nook Project</string><key>CFBundleTypeRole</key><string>Editor</string><key>LSItemContentTypes</key><array><string>local.nook.project</string></array><key>LSTypeIsPackage</key><true/></dict></array>
</dict></plist>
P
codesign --force --sign - $A && codesign --verify --strict $A && echo "built $A"

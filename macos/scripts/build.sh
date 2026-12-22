#!/bin/bash
# Builds build/ClipSave.app. Usage: scripts/build.sh [release|debug]
# Run scripts/vendor.sh first to get an app that needs nothing else installed.
set -euo pipefail
cd "$(dirname "$0")/.."
config=${1:-release}
swift build -c "$config"
out=build; [ "$config" = debug ] && out=build/debug
app="$out/ClipSave.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c "$config" --show-bin-path)/ClipSave" "$app/Contents/MacOS/"
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$app/Contents/Resources/"
# These packages are pure Python, so any recent Python can run them.
uv pip install --quiet --python-version 3.13 --target "$app/Contents/Resources/pylib" yt-dlp yt-dlp-ejs certifi
rm -rf "$app/Contents/Resources/pylib/bin"
find "$app/Contents/Resources/pylib" -name __pycache__ -type d -prune -exec rm -rf {} +
if [ -d build/vendor/runtime ]; then cp -R build/vendor/runtime "$app/Contents/Resources/runtime"; fi
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>ClipSave</string>
<key>CFBundleExecutable</key><string>ClipSave</string>
<key>CFBundleIdentifier</key><string>com.taipham.clipsave</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSDownloadsFolderUsageDescription</key><string>ClipSave saves your files in the Downloads folder.</string>
</dict></plist>
P
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "Built $PWD/$app"

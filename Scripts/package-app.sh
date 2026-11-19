#!/bin/zsh
set -euo pipefail

script_root="$(cd "$(dirname "$0")/.." && pwd)"
swift build --package-path "$script_root" -c release
bin_path="$(cd "$script_root" && swift build -c release --show-bin-path)"
app_path="$script_root/dist/qETRC.app"

rm -rf "$app_path"
mkdir -p "$app_path/Contents/MacOS" "$app_path/Contents/Resources"
cp "$bin_path/QETRCMac" "$app_path/Contents/MacOS/QETRCMac"
cp "$script_root/Packaging/Info.plist" "$app_path/Contents/Info.plist"
codesign --force --sign - "$app_path"

echo "Created $app_path"

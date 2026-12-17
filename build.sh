#!/bin/zsh
set -eu
cd "${0:A:h}"
app=StudioSwitch.app
mkdir -p "$app/Contents/MacOS"
cp Info.plist "$app/Contents/"
mkdir -p "$app/Contents/Resources"
icons=$(mktemp -d)
trap 'rm -rf "$icons"' EXIT
setdir="$icons/StudioSwitch.iconset"
mkdir "$setdir"
for n in 16 32 128 256 512; do
  sips -z "$n" "$n" StudioSwitch.png --out "$setdir/icon_${n}x${n}.png" >/dev/null
  sips -z "$((2*n))" "$((2*n))" StudioSwitch.png --out "$setdir/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$setdir" -o "$app/Contents/Resources/StudioSwitch.icns"
xcrun swiftc main.swift MenuIcon.swift -o "$app/Contents/MacOS/StudioSwitch"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

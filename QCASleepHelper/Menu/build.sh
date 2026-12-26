#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=../build/QCARomeMenu/0.3.1
app="$out/QCASleepHelper.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers"
mkdir -p "$app/Contents/Resources"
./icon.sh "$@"
cp ../build/QCARomeSleepHelper/0.1.0/QCARomeSleepHelper "$app/Contents/Helpers/QCASleepHelper"
bundleID=$(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist")
codesign -fs - --identifier "$bundleID" "$app/Contents/Helpers/QCASleepHelper"
cd ..
xcrun swiftc -O -whole-module-optimization -parse-as-library -target x86_64-apple-macos26.0 -module-cache-path build/QCARomeMenu/0.3.1/modules Menu/Health.swift Menu/Menu.swift Menu/Status.swift Menu/Panel.swift -o "Menu/$app/Contents/MacOS/QCASleepHelper"
cd Menu
codesign -fs - --identifier "$bundleID" "$app"
codesign --verify --deep --strict "$app"

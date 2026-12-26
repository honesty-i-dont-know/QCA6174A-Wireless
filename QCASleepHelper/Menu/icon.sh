#!/bin/sh
set -eu
cd "$(dirname "$0")"
out="$(cd ../build/QCARomeMenu/0.3.1 && pwd)"
contents="$out/QCASleepHelper.app/Contents"
mkdir -p "$out/catalog" "$contents/Resources"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
if [ "${1:-}" != --use-compiled ]; then
    xcrun actool --compile "$out/catalog" --platform macosx --minimum-deployment-target 26.0 --target-device mac --app-icon QCASleepHelper --output-partial-info-plist "$out/catalog-info.plist" --output-format human-readable-text --warnings --errors "$PWD/QCASleepHelper.icon"
fi
cp "$out/catalog/Assets.car" "$out/catalog/QCASleepHelper.icns" "$contents/Resources/"
cp Info.plist "$contents/"
/usr/libexec/PlistBuddy -c "Merge '$out/catalog-info.plist'" "$contents/Info.plist"
test "$(plutil -extract CFBundleIconName raw "$contents/Info.plist")" = QCASleepHelper

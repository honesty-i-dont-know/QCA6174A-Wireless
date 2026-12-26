#!/bin/bash
# SPDX-License-Identifier: GPL-2.0-or-later
set -euo pipefail
cd "$(dirname "$0")/../.."
name=QCA6174Bluetooth
src=kext/$name
version=$(plutil -extract CFBundleVersion raw "$src/Info.plist")
[[ "$version" == 0.3.0 ]]
out=build/experimental/$name/$version
obj=$out/work
dst=$out/$name.kext/Contents
mkdir -p "$obj" "$dst/MacOS"
zip=build/deps/Lilu-1.7.2-DEBUG.zip
echo "e95df95d82e8b151047abf359ecd9c853755c59293e19dfcc3907da8fbd8cf89  $zip" | shasum -a 256 -c -
python3 -I -m zipfile -e "$zip" "$obj"
lilu=$obj/Lilu.kext/Contents/Resources
sdk=$(xcrun --sdk macosx --show-sdk-path)
common=(-arch x86_64 -isysroot "$sdk" -mmacosx-version-min=26.0 -mkernel -nostdinc -O2 -fno-builtin -fno-common -fno-stack-protector -mno-red-zone
  -I"$sdk/System/Library/Frameworks/Kernel.framework/Headers" -I"$lilu" -Isrc/core -DKERNEL -DKERNEL_PRIVATE -DDRIVER_PRIVATE -DAPPLE -DNeXT -D__ACIDANTHERA_MAC_SDK=260000
  -DPRODUCT_NAME="$name" -DMODULE_VERSION="$version" -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations -Wno-inconsistent-missing-override)
cpp=(-std=c++17 -fapple-kext -fno-rtti -fno-exceptions)
fix=kext/QCARomeBluetoothFixup
ram=kext/QCARomePatchRAM
# Apply source deltas to disposable copies only.
for file in "$fix/QCARomeBluetoothFixup.cpp" "$ram/QCARomePatchRAM.cpp"; do
    base=$(basename "$file" .cpp)
    cp "$file" "$obj/$base.cpp"
    patch -f -F 0 "$obj/$base.cpp" < "$src/$base.patch"
done
python3 -I scripts/gen_firmware_header.py "$obj/qca_rome_firmware.h" --cache firmware/qca
common+=(-I"$ram" -I"$obj")
for unit in QCARomeBluetoothFixup QCARomePatchRAM; do
    clang++ "${common[@]}" "${cpp[@]}" -Werror -c "$obj/$unit.cpp" -o "$obj/$unit.o"
done
clang++ "${common[@]}" "${cpp[@]}" -Werror -c "$fix/BlueTool.cpp" -o "$obj/BlueTool.o"
for unit in qca_rome qca_lifecycle; do
    clang "${common[@]}" -std=gnu11 -Werror -c "src/core/$unit.c" -o "$obj/$unit.o"
done
clang++ "${common[@]}" "${cpp[@]}" -c "$lilu/Library/plugin_start.cpp" -o "$obj/start.o"
clang "${common[@]}" -std=gnu11 -Werror -c src/core/qca_hci_filter.c -o "$obj/filter.o"
bin=$dst/MacOS/$name
clang++ -arch x86_64 -isysroot "$sdk" -mmacosx-version-min=26.0 -nostdlib -Wl,-kext "$obj/QCARomeBluetoothFixup.o" "$obj/QCARomePatchRAM.o" "$obj/qca_rome.o" "$obj/qca_lifecycle.o" "$obj/BlueTool.o" "$obj/start.o" "$obj/filter.o" -lkmodc++ -lkmod -o "$bin"
cp "$src/Info.plist" "$dst/"
plutil -lint "$dst/Info.plist"
file "$bin"
shasum -a 256 "$bin"

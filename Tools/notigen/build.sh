#!/bin/sh
set -eu

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project_root=$(CDPATH= cd -- "$package_dir/../.." && pwd)
build_dir="$package_dir/build"

swift build --package-path "$package_dir"
bin_dir=$(swift build --show-bin-path --package-path "$package_dir")
mkdir -p "$build_dir/NotiGen Default.app/Contents/MacOS"
cp "$bin_dir/notigen" "$build_dir/notigen"
cp "$bin_dir/NotiGenSender" "$build_dir/NotiGen Default.app/Contents/MacOS/NotiGenSender"
cp "$package_dir/Resources/NotiGenDefault-Info.plist" "$build_dir/NotiGen Default.app/Contents/Info.plist"
codesign --force --deep --sign - "$build_dir/NotiGen Default.app"
printf 'Built CLI: %s\n' "$build_dir/notigen"
printf 'Built sender: %s\n' "$build_dir/NotiGen Default.app"

#!/bin/sh
set -eu

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
project_root=$(CDPATH= cd -- "$package_dir/../.." && pwd)
build_dir="$package_dir/build"

swift build --package-path "$package_dir"
bin_dir=$(swift build --show-bin-path --package-path "$package_dir")
mkdir -p "$build_dir"
swift "$package_dir/Scripts/GenerateSenderIcons.swift" "$build_dir"
cp "$bin_dir/notigen" "$build_dir/notigen"
for sender in default mail chat; do
  case "$sender" in
    default) display="NotiGen Default" ;;
    mail) display="NotiGen Mail" ;;
    chat) display="NotiGen Chat" ;;
  esac
  app="$build_dir/$display.app"
  mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
  cp "$bin_dir/NotiGenSender" "$app/Contents/MacOS/NotiGenSender"
  cp "$package_dir/Resources/NotiGenDefault-Info.plist" "$app/Contents/Info.plist"
  cp "$build_dir/$display.icns" "$app/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleIconFile string AppIcon.icns' "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier dev.notigen.sender.$sender" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleName $display" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleDisplayName $display" "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleShortVersionString string 0.1.0' "$app/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c 'Add :CFBundleVersion string 1' "$app/Contents/Info.plist"
  codesign --force --deep --sign - "$app"
done
printf 'Built CLI: %s\n' "$build_dir/notigen"
printf 'Built senders: %s\n' "$build_dir/NotiGen Default.app, NotiGen Mail.app, NotiGen Chat.app"

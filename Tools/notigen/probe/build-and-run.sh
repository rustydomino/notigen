#!/bin/sh
set -eu

project_root=$(CDPATH= cd -- "$(dirname -- "$0")/../../.." && pwd)
probe_dir="$project_root/Tools/notigen/probe"
app="$project_root/build/NotiGenProbe.app"
result="$project_root/build/notigen-probe-result.txt"

mkdir -p "$app/Contents/MacOS"
rm -f "$result"
cp "$probe_dir/Info.plist" "$app/Contents/Info.plist"
swiftc "$probe_dir/main.swift" -framework AppKit -framework UserNotifications \
  -module-cache-path "$project_root/build/ModuleCache" \
  -o "$app/Contents/MacOS/NotiGenProbe"
codesign --force --deep --sign - "$app"

if [ "${1-}" = "--build-only" ]; then
  printf 'Built %s\n' "$app"
  exit 0
fi

open -n -W "$app" --args "$result"
if [ -f "$result" ]; then
  cat "$result"
else
  printf 'Probe did not write a result file. Check whether macOS blocked launch.\n' >&2
  exit 1
fi

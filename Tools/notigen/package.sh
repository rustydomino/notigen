#!/bin/sh
set -eu

package_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
build_dir="$package_dir/build"
version=0.1.0
package_name="NotiGen-$version-macos"
mkdir -p "$build_dir"
stage=$(mktemp -d "$build_dir/.package.XXXXXX")
archive_tmp="$stage/$package_name.zip"
archive="$build_dir/$package_name.zip"

cleanup() {
  rm -rf "$stage"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

sh "$package_dir/build.sh"
app="$stage/NotiGen.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Helpers" "$app/Contents/Resources"
cp "$build_dir/notigen" "$app/Contents/MacOS/notigen"
cp "$package_dir/Resources/NotiGenApp-Info.plist" "$app/Contents/Info.plist"
cp "$build_dir/NotiGen Default.icns" "$app/Contents/Resources/NotiGen.icns"
for display in "NotiGen Default" "NotiGen Mail" "NotiGen Chat"; do
  cp -R "$build_dir/$display.app" "$app/Contents/Helpers/$display.app"
done
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

ditto -c -k --sequesterRsrc --keepParent "$app" "$archive_tmp"
mv -f "$archive_tmp" "$archive"
printf 'Package: %s\n' "$archive"
printf 'Contents: NotiGen.app with the CLI and three sender apps in Contents/Helpers\n'
printf 'Signing: ad hoc for local testing; not notarized for public download\n'

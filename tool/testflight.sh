#!/bin/bash
# Builds the iOS app from this checkout and uploads it to TestFlight:
#
#   tool/testflight.sh
#
# Needs a Mac whose Xcode is signed in to the Apple account that owns the
# team below. The build number is the commit count, so each upload from a
# later main is newer. Apple takes a few minutes to process an upload before
# TestFlight offers it.
set -euo pipefail
team=L8UT46V5EB
root=$(cd "$(dirname "$0")/.." && pwd)
build=$(git -C "$root" rev-list --count HEAD)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# Writes export options that end in $1: "export" (a local file) or "upload".
options() {
  cat >"$work/$1.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>$1</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$team</string>
</dict></plist>
PLIST
}
options export
options upload

cd "$root/ui"
flutter build ipa --release --build-number="$build" \
  --export-options-plist="$work/export.plist"
xcodebuild -exportArchive -allowProvisioningUpdates \
  -archivePath build/ios/archive/Runner.xcarchive \
  -exportOptionsPlist "$work/upload.plist" \
  -exportPath "$work/upload"
echo "Uploaded build $build"

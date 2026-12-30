#!/bin/bash
# Ships this commit to the iPhone app. .github/workflows/ios.yml runs it:
#
#   tool/ship_ios.sh [--release]
#
# Sends a Shorebird patch to the last TestFlight build. When ui/ios changed
# since that build, or Shorebird refuses the patch (a plugin's native code
# changed), or with --release, it makes a new TestFlight build instead.
#
# Each TestFlight build is tagged ios/<version>+<build number> once it is
# uploaded, so patches only ever go to a build that phones can install.
#
# Needs SHOREBIRD_TOKEN, and an App Store Connect Team Key with the Admin
# role (which signing needs): ASC_KEY_ID, ASC_ISSUER_ID and ASC_KEY_P8, the
# contents of its .p8 file.
set -euo pipefail
team=L8UT46V5EB
cd "$(dirname "$0")/../ui"

release() {
  local version build work
  version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' pubspec.yaml)
  build=$(git rev-list --count HEAD)
  work=$(mktemp -d)
  # shellcheck disable=SC2064 # $work is local, so it must expand now.
  trap "rm -rf '$work'" EXIT
  printf '%s\n' "$ASC_KEY_P8" >"$work/key.p8"
  cat >"$work/export.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>signingStyle</key><string>automatic</string>
<key>teamID</key><string>$team</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
  # The export signs the app, with a certificate Apple holds.
  shorebird release ios --no-codesign --build-number="$build"
  xcodebuild -exportArchive -allowProvisioningUpdates \
    -archivePath build/ios/archive/Runner.xcarchive \
    -exportOptionsPlist "$work/export.plist" \
    -exportPath "$work/upload" \
    -authenticationKeyPath "$work/key.p8" \
    -authenticationKeyID "$ASC_KEY_ID" \
    -authenticationKeyIssuerID "$ASC_ISSUER_ID"
  git tag "ios/$version+$build"
  git push origin "ios/$version+$build"
  echo "Uploaded $version+$build to TestFlight"
}

last=$(git describe --tags --match 'ios/*' --abbrev=0 2>/dev/null || true)
if [[ ${1:-} == --release ]]; then
  release
elif [[ -z $last ]]; then
  echo "No TestFlight build yet: making one"
  release
elif ! git diff --quiet "$last" HEAD -- ios; then
  echo "The native project changed since $last: a new TestFlight build"
  release
elif ! shorebird patch ios --release-version="${last#ios/}" \
  --track=stable --no-codesign; then
  echo "Shorebird didn't patch $last: a new TestFlight build instead"
  release
fi

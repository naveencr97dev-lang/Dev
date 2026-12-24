#!/bin/bash
# Steps for the Folio workflow on GitHub's Macs. Run from pdf-reader/: tools/ci.sh project | test <target> | ipa
set -euo pipefail

case "$1" in
project)
  # The ready-made XcodeGen: Homebrew compiles it from source on Intel Macs, which takes 7 minutes.
  curl -fsSL --retry 3 -o "$RUNNER_TEMP/xcodegen.zip" https://github.com/yonaskolb/XcodeGen/releases/download/2.44.1/xcodegen.zip
  echo "a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c
  unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP"
  xcodebuild -version
  "$RUNNER_TEMP/xcodegen/bin/xcodegen" generate
  ;;
test)
  UDID=$(xcrun simctl list devices available | grep -E "iPhone [0-9]+ Pro Max" | sort -V | tail -1 | grep -oE "[0-9A-F]{8}-[0-9A-F-]{27}")
  # The simulator starts while the app builds. Testing waits until it is fully up.
  xcrun simctl boot "$UDID" || true
  xcodebuild build-for-testing -project Folio.xcodeproj -scheme Folio -destination "id=$UDID" \
    -derivedDataPath build/tests CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|warning: .*pdf-reader|\*\*"
  xcrun simctl bootstatus "$UDID" -b
  xcodebuild test-without-building -project Folio.xcodeproj -scheme Folio -destination "id=$UDID" \
    -derivedDataPath build/tests -only-testing:"$2" -resultBundlePath "$RUNNER_TEMP/$2.xcresult" 2>&1 \
    | grep -E "error:|Test Case|Executed|\*\*|failed|Text |LINE |Import took|Share screen|Wrong turn"
  ;;
ipa)
  xcodebuild archive -project Folio.xcodeproj -scheme Folio -configuration Release \
    -destination 'generic/platform=iOS' -archivePath build/Folio.xcarchive \
    CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO CODE_SIGNING_ALLOWED=NO 2>&1 | grep -E "error:|warning: .*pdf-reader|\*\*"
  mkdir -p build/Payload
  cp -R build/Folio.xcarchive/Products/Applications/Folio.app build/Payload/
  cd build
  zip -qry Folio-unsigned.ipa Payload
  ls -lh Folio-unsigned.ipa
  ;;
esac

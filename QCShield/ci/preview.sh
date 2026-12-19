#!/bin/bash
# Smoke-test the offline dashboard on a clean GitHub-hosted simulator.
set -euo pipefail
cd "$(dirname "$0")/.."
udid=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
runtimes=json.load(sys.stdin)["devices"]
devices=[d for key in sorted(runtimes,reverse=True) if "iOS-" in key for d in runtimes[key] if d["name"].startswith("iPhone")]
preferred=next((d for d in devices if d["name"]=="iPhone 16 Pro"),devices[0])
print(preferred["udid"])')
xcrun simctl boot "$udid" || true
trap 'xcrun simctl shutdown "$udid" || true' EXIT
xcodebuild -quiet -project QCShield.xcodeproj -scheme QCShield -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$PWD/build/Preview" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
app=build/Preview/Build/Products/Debug-iphonesimulator/QCShield.app
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
xcrun simctl ui "$udid" appearance light
xcrun simctl launch "$udid" com.quocchien.QCShield -PreviewDashboard -AppleLanguages '(vi)' -AppleLocale vi_VN
sleep 5
mkdir -p build/screens
xcrun simctl io "$udid" screenshot build/screens/QCShield-Light.png
xcrun simctl ui "$udid" appearance dark
sleep 2
xcrun simctl io "$udid" screenshot build/screens/QCShield-Dark.png

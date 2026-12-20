#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bundle_id="${QC_BUNDLE_ID:-com.quocchien.QCShield}"
if ! [[ "$bundle_id" =~ ^[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)+$ ]]; then
  echo 'QC_BUNDLE_ID must be a reverse-DNS identifier' >&2
  exit 1
fi
plutil -lint QCShield.xcodeproj/project.pbxproj App/Info.plist Tunnel/Info.plist Shared/QCShield.entitlements
mkdir -p build
xcrun clang -std=c11 -Wall -Wextra -Werror -c Tunnel/DNSPacket.c -o build/packet.o
xcrun swiftc -import-objc-header Tunnel/DNSPacket.h Shared/Rules.swift Shared/PrivacyFilters.swift Shared/Policy.swift Shared/Activation.swift Tunnel/DNSFilter.swift \
  App/PersonalRules.swift Tests/PrivacyTests.swift Tests/PersonalTests.swift Tests/PolicyTests.swift build/packet.o -o build/check-policy
./build/check-policy
if [[ "${GITHUB_ACTIONS:-false}" == true ]]; then
  # No live credentials. Check that the API is reachable and refuses a dummy session.
  python3 Tests/check_access.py
fi
xcodebuild -project QCShield.xcodeproj -scheme QCShield -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$PWD/build/DerivedData" \
  QC_BUNDLE_ID="$bundle_id" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO \
  CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}" build
rm -rf build/Payload build/output
mkdir -p build/Payload
ditto build/DerivedData/Build/Products/Release-iphoneos/QCShield.app build/Payload/QCShield.app

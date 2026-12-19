#!/bin/bash
# Use only on an ephemeral GitHub-hosted macOS runner.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${IOS_P12_BASE64:?missing P12}" "${IOS_P12_PASSWORD:?missing P12 password}"
: "${IOS_APP_PROFILE_BASE64:?missing app profile}" "${IOS_TUNNEL_PROFILE_BASE64:?missing tunnel profile}"
umask 077
tmp=$(mktemp -d "$RUNNER_TEMP/qcshield.XXXXXX")
keychain="$tmp/ci.keychain-db"
cleanup() {
  security delete-keychain "$keychain" 2>/dev/null || true
  rm -rf "$tmp"
}
trap cleanup EXIT
password=$(openssl rand -hex 24)
printf '%s' "$IOS_P12_BASE64" | base64 -D > "$tmp/sign.p12"
printf '%s' "$IOS_APP_PROFILE_BASE64" | base64 -D > "$tmp/App.mobileprovision"
printf '%s' "$IOS_TUNNEL_PROFILE_BASE64" | base64 -D > "$tmp/Tunnel.mobileprovision"
unset IOS_P12_BASE64 IOS_APP_PROFILE_BASE64 IOS_TUNNEL_PROFILE_BASE64
security create-keychain -p "$password" "$keychain"
security set-keychain-settings -lut 900 "$keychain"
security unlock-keychain -p "$password" "$keychain"
security import "$tmp/sign.p12" -k "$keychain" -P "$IOS_P12_PASSWORD" -T /usr/bin/codesign
unset IOS_P12_PASSWORD
security set-key-partition-list -S apple-tool:,apple: -s -k "$password" "$keychain" >/dev/null
security list-keychains -d user -s "$keychain"
for target in App Tunnel; do
  security cms -D -i "$tmp/$target.mobileprovision" > "$tmp/$target.plist"
done
security find-identity -v -p codesigning "$keychain" > "$tmp/identities"
app=build/Payload/QCShield.app
tunnel="$app/PlugIns/Tunnel.appex"
identity=$(python3 ci/profiles.py "$tmp" "$app" "$tunnel")
for target in Tunnel App; do
  dir="$tunnel"
  if [[ "$target" == App ]]; then dir="$app"; fi
  cp "$tmp/$target.mobileprovision" "$dir/embedded.mobileprovision"
  codesign --force --sign "$identity" --keychain "$keychain" --timestamp=none \
    --generate-entitlement-der --entitlements "$tmp/$target.xcent" "$dir"
  codesign --verify --strict "$dir"
done

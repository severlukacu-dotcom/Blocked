#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../build"
app=Payload/QCShield.app
ext="$app/PlugIns/Tunnel.appex"
test -x "$app/QCShield"
test -x "$ext/Tunnel"
lipo "$app/QCShield" -verify_arch arm64
lipo "$ext/Tunnel" -verify_arch arm64
cmp ../Shared/domains.txt "$app/domains.txt"
cmp ../Shared/domains.txt "$ext/domains.txt"
bid=$(plutil -extract CFBundleIdentifier raw -o - "$app/Info.plist")
test "$(plutil -extract CFBundleIdentifier raw -o - "$ext/Info.plist")" = "$bid.Tunnel"
test "$(plutil -extract NSExtension.NSExtensionPrincipalClass raw -o - "$ext/Info.plist")" = "Tunnel.PacketTunnelProvider"
test "$(plutil -extract NSExtension.NSExtensionPointIdentifier raw -o - "$ext/Info.plist")" = "com.apple.networkextension.packet-tunnel"
variant=unsigned
if [[ -f "$app/embedded.mobileprovision" || -f "$ext/embedded.mobileprovision" ]]; then
  test -f "$app/embedded.mobileprovision"
  test -f "$ext/embedded.mobileprovision"
  codesign --verify --deep --strict --verbose=2 "$app"
  variant=signed
fi
mkdir -p output
cp ../Shared/QCShield.entitlements output/
name="QCShield-$variant.ipa"
COPYFILE_DISABLE=1 /usr/bin/zip -q -r -y "output/$name" Payload
cd output
unzip -tq "$name"
shasum -a 256 "$name" | tee "$name.sha256"

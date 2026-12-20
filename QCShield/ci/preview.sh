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
# The simulator needs an application identity for its own local Keychain.
# Xcode supplies the simulated entitlements and ad hoc signature. No device profiles.
xcodebuild -quiet -project QCShield.xcodeproj -scheme QCShield -configuration Debug \
  -destination "platform=iOS Simulator,id=$udid" -derivedDataPath "$PWD/build/Preview" \
  CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_IDENTITY="-" build
app=build/Preview/Build/Products/Debug-iphonesimulator/QCShield.app
codesign --verify --strict "$app"
xcrun simctl bootstatus "$udid" -b
xcrun simctl install "$udid" "$app"
xcrun simctl ui "$udid" appearance light
xcrun simctl launch "$udid" com.quocchien.QCShield -PreviewDashboard -CheckKeychain -AppleLanguages '(vi)' -AppleLocale vi_VN
sleep 5
mkdir -p build/screens
xcrun simctl io "$udid" screenshot build/screens/QCShield-Light.png
# Run the same binary against sample 1.4 storage on the disposable simulator.
xcrun simctl terminate "$udid" com.quocchien.QCShield
container=$(xcrun simctl get_app_container "$udid" com.quocchien.QCShield data)
test -f "$container/Library/Caches/qc-keychain-ok"
echo "Passed simulator Keychain create, update and read and reinstall marker reset with stable device UID"
python3 - "$container" <<'FIXTURE'
import json,sys,uuid
from pathlib import Path
old=Path(sys.argv[1])/"Library/Application Support/QCShield/groups-v1.json"
old.parent.mkdir(exist_ok=True,parents=True)
def group(name,symbol,hosts):
    return dict(id=str(uuid.uuid4()),name=name,symbol=symbol,enabled=True,
                entries=[dict(id=str(uuid.uuid4()),host=h,enabled=True) for h in hosts])
apple=group("Dịch vụ Apple","globe",Path("Shared/domains.txt").read_text().splitlines())
personal=group("Nhóm mẫu","folder.fill",["example.org","news.example.net"])
with old.open("x") as f:
    json.dump({"groups":[personal,apple]},f)
FIXTURE
xcrun simctl ui "$udid" appearance dark
xcrun simctl launch "$udid" com.quocchien.QCShield -PreviewDashboard -AppleLanguages '(vi)' -AppleLocale vi_VN
sleep 4
python3 - "$container" <<'CHECK'
import json,sys
from pathlib import Path
saved=json.loads((Path(sys.argv[1])/"Library/Application Support/QCShield/groups-v1.json").read_text())
a,b=saved["groups"]
assert a["name"]=="Block My iPhone" and a["origin"]=="builtIn" and len(a["entries"])==11
assert b["origin"]=="personal" and [entry["host"] for entry in b["entries"]]==["example.org","news.example.net"]
print("Simulator loaded and migrated the 1.4 fixture.")
CHECK
sleep 2
xcrun simctl io "$udid" screenshot build/screens/QCShield-Dark.png
# Open the actual editors with the same offline, disposable fixture.
for page in Privacy Key Batch Backup Tools; do
  xcrun simctl terminate "$udid" com.quocchien.QCShield
  if [[ "$page" == Batch ]]; then xcrun simctl ui "$udid" appearance light; else xcrun simctl ui "$udid" appearance dark; fi
  xcrun simctl launch "$udid" com.quocchien.QCShield -PreviewDashboard "-Preview$page" -AppleLanguages '(vi)' -AppleLocale vi_VN
  sleep 5
  xcrun simctl io "$udid" screenshot "build/screens/QCShield-$page.png"
done

"""Prepare a minimal set of device entitlements from Apple-issued profiles."""
import datetime
import hashlib
from pathlib import Path
import plistlib
import re
import sys

def require(value, message):
    if not value:
        raise SystemExit(message)

def prepare(folder, app, tunnel):
    ids = set(re.findall(r'\b[A-Fa-f0-9]{40}\b', (folder / "identities").read_text().upper()))
    team, devices = None, None
    key = "com.apple.developer.networking.networkextension"
    for target, bundle in (("App", app), ("Tunnel", tunnel)):
        profile = plistlib.loads((folder / (target + ".plist")).read_bytes())
        name = plistlib.loads((bundle / "Info.plist").read_bytes())["CFBundleIdentifier"]
        e = profile["Entitlements"]
        expiry = profile["ExpirationDate"].replace(tzinfo=datetime.timezone.utc)
        require(expiry > datetime.datetime.now(datetime.timezone.utc), target + " profile expired")
        require("packet-tunnel-provider" in e.get(key, []), target + " lacks Packet Tunnel")
        newteam = e["com.apple.developer.team-identifier"]
        require(team is None or team == newteam, "Apple team mismatch")
        team = newteam
        require(e["application-identifier"] in [p + "." + name for p in profile["ApplicationIdentifierPrefix"]],
                target + " does not match " + name)
        permitted = set(profile.get("ProvisionedDevices", []))
        require(permitted, "Provide a Development or Ad Hoc profile with registered device UDIDs")
        devices = permitted if devices is None else devices & permitted
        require(devices, "No common registered device")
        ids &= {hashlib.sha1(cert).hexdigest().upper() for cert in profile["DeveloperCertificates"]}
        require(ids, "No common valid signing identity for both profiles and P12")
        signed = {"application-identifier": e["application-identifier"],
                  "com.apple.developer.team-identifier": team,
                  "get-task-allow": e.get("get-task-allow", False),
                  key: ["packet-tunnel-provider"]}
        (folder / (target + ".xcent")).write_bytes(plistlib.dumps(signed))
    return sorted(ids)[0]

if __name__ == "__main__":
    print(prepare(*map(Path, sys.argv[1:])))

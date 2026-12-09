#!/bin/sh
# Check the packaging shared by unsigned CI archives and signed TestFlight candidates.
set -eu
artifact=${1:?Pass a Logos xcarchive or exported App Store IPA}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
case "$artifact" in
    *.ipa) ditto -x -k "$artifact" "$tmp"; app="$tmp/Payload/Logos.app" ;;
    *) app="$artifact/Products/Applications/Logos.app" ;;
esac
extension="$app/PlugIns/LogosShield.appex"
value() { /usr/libexec/PlistBuddy -c "Print :$2" "$1/Info.plist"; }
expect() {
    actual=$(value "$1" "$2")
    if [ "$actual" != "$3" ]; then
        echo "Unexpected $2 in $1/Info.plist" >&2
        exit 1
    fi
}
expect "$app" CFBundleIdentifier org.logosgye.filterpilot
expect "$extension" CFBundleIdentifier org.logosgye.filterpilot.shield
expect "$extension" CFBundleVersion "$(value "$app" CFBundleVersion)"
expect "$extension" CFBundleShortVersionString "$(value "$app" CFBundleShortVersionString)"
expect "$app" ReaderAPIOrigin https://app.withlogos.app
for key in ReaderDevelopmentCertificateHash LocalEmailTest SimulatorAuthOrigin LocalPairingOrigin; do
    expect "$app" "$key" ""
done
plutil -lint "$app/PrivacyInfo.xcprivacy"

# Unsigned CI archives still exercise the packaging checks above.
case "$artifact" in
    *.ipa) distribution=true ;;
    *) distribution=false; [ -d "$app/_CodeSignature" ] || exit 0 ;;
esac
codesign --verify --deep --strict "$app"
for bundle in "$app" "$extension"; do
    codesign --display --entitlements - --xml "$bundle" >"$tmp/entitlements.plist" 2>/dev/null
    security cms -D -i "$bundle/embedded.mobileprovision" >"$tmp/profile.plist"
    python3 - "$tmp" "$bundle" "$distribution" <<'PYTHON'
import plistlib
import sys
from pathlib import Path

temp, bundle = map(Path, sys.argv[1:3])
signed = plistlib.loads((temp / "entitlements.plist").read_bytes())
profile = plistlib.loads((temp / "profile.plist").read_bytes())
allowed = profile["Entitlements"]
identifier = plistlib.loads((bundle / "Info.plist").read_bytes())["CFBundleIdentifier"]
team = profile["TeamIdentifier"][0]
for values in (signed, allowed):
    if values.get("application-identifier") != team + "." + identifier or values.get("com.apple.developer.family-controls") is not True:
        sys.exit(f"{identifier} lacks matching Family Controls signing")
    if bundle.suffix == ".app" and "dns-settings" not in values.get("com.apple.developer.networking.networkextension", []):
        sys.exit(f"{identifier} lacks DNS settings signing")
if sys.argv[3] == "true" and (signed.get("get-task-allow") or allowed.get("get-task-allow")
                              or profile.get("ProvisionedDevices") or profile.get("ProvisionsAllDevices")):
    sys.exit(f"{identifier} needs an App Store distribution profile")
print(f"Validated signing and entitlements for {identifier}")
PYTHON
done

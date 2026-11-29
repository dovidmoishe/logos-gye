#!/bin/sh
# Check the packaging shared by unsigned CI archives and signed TestFlight candidates.
set -eu
app="${1:?Pass the path to a Logos xcarchive}/Products/Applications/Logos.app"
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

# Logos mobile release

## iPhone to internal TestFlight

1. Keep the existing pilot identifiers for an in-place upgrade: `org.logosgye.filterpilot` and `org.logosgye.filterpilot.shield`. In the paid Apple Developer team, confirm the App Store Connect record and verify the main identifier supports DNS Settings. The Account Holder requests Family Controls **distribution** for both identifiers and checks that Apple has assigned it. [Apple’s Family Controls instructions](https://developer.apple.com/documentation/familycontrols/requesting-the-family-controls-entitlement)
2. Select that team for both targets and use Xcode Organizer distribution signing. Increment the build number on both targets together for each upload. Run `apps/ios/scripts/check-release-archive.sh path/to/Logos.ipa` against the App Store export to validate both embedded profiles, signatures and entitlements. Archive the Release scheme for an iOS device, then validate before uploading to internal TestFlight. An unsigned archive checks packaging locally. TestFlight requires a signed export with matching profiles for the app and embedded extension. [Distributing builds](https://developer.apple.com/documentation/xcode/distributing-your-app-for-beta-testing-and-releases)
3. Install over the pilot on the test iPhone. Check Keychain session continuity, first launch as a new user, six-digit sign-in on the deployed API, online and offline reading, and revoking each direction of partner sharing. Coordinate the OTP rollout with the installed app versions: the older iPhone build requires eight digits.
4. On Wi-Fi and LTE, confirm DNS permission, diagnostic success, Screen Time approval, the shield, consented counts, email cooldown, and disabling protection. Exercise VPN, Private Relay, network loss and device restart. For weekly reporting, verify a closed production week and delivery before promising it to testers.
5. Verify **Account → Delete account** on a synthetic account and confirm sign-in sessions, connected devices, reading activity and partner data are removed. Check the public deletion path at `/delete-account` and supply that URL in Google Play's Data safety form. Set the server-only legacy Supabase credential before testing deletion for an imported account. Publish the privacy and support page and reconcile the store privacy answers with email, DNS reporting, reading data, recipients and retention. [Apple account deletion](https://developer.apple.com/support/offering-account-deletion-in-your-app/) · [Google Play account deletion](https://support.google.com/googleplay/android-developer/answer/13327111)
6. Prepare screenshots, age rating, review notes explaining optional protection, and a working reviewer sign-in path for email OTP. Keep production DNS and mail credentials on the server. Confirm backup restoration and worker health before expanding beyond internal testers.

### Record the iPhone network check

Select the installed Logos profile under **Settings → General → VPN & Device Management → DNS**. Keep the iPhone unlocked. Run the check on Wi-Fi, then turn Wi-Fi off on the phone and repeat with `TEST_RUNNER_LOGOS_TEST_INTERFACE=cellular` and a separate result bundle. The test records the active interface, checks the harmless fixture and resolves the comparison site. A profile awaiting selection fails with the setup instruction from the app.

```sh
TEST_RUNNER_LOGOS_TEST_SELECTED_DNS=1 TEST_RUNNER_LOGOS_TEST_INTERFACE=wifi \
  xcodebuild -project apps/ios/Logos.xcodeproj -scheme Logos -configuration Release \
  -destination "platform=iOS,id=$IPHONE_UDID" DEVELOPMENT_TEAM="$APPLE_TEAM_ID" \
  -only-testing:PilotUITests/PilotUITests/testSelectedDNSBlocksHarmlessFixtureOnPhone \
  -resultBundlePath "$RESULT_BUNDLE" test
```

## Android pilot

The native Android pilot includes email sign-in, the reader, check-ins, device protection and two-way accountability. On a physical Android phone, verify DNS filtering on Wi-Fi and cellular, switching to and from another VPN, app pause permissions and filter removal. With both partners opted in, confirm that a grouped block appears in the report and the check-in email arrives. Confirm the Play application ID and signing owners before the first internal-track upload. [Android build and test instructions](../apps/android/README.md)


Build the Android 16 release bundle from `apps/android` with `./gradlew :app:bundleRelease`. To sign with the registered Play upload key, supply `LOGOS_UPLOAD_STORE` (absolute path), `LOGOS_UPLOAD_ALIAS`, `LOGOS_UPLOAD_STORE_PASSWORD` and `LOGOS_UPLOAD_KEY_PASSWORD` through the release environment. Check the bundle with `bundletool validate --bundle=app/build/outputs/bundle/release/app-release.aab` and verify the upload certificate fingerprint against Play Console before using the internal track.

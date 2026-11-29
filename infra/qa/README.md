# Comparing the mobile apps

Use an iPhone simulator and a Pixel emulator with the default text size, English, and a signed-out test account. Start with a fresh installation of the Android local debug build. The capture scripts exercise guest flows and leave the emulator on Home. They can run without a live API.

From the repository root, substitute your device IDs and put Android SDK platform-tools on your PATH.

```sh
out=$(mktemp -d)
(cd apps/android && ./gradlew -PlocalApi=true assembleDebug)
adb -s emulator-5554 install apps/android/app/build/outputs/apk/debug/app-debug.apk
python3 infra/qa/capture-android.py emulator-5554 "$out"
xcodebuild -project apps/ios/Logos.xcodeproj -scheme Logos \
  -destination "platform=iOS Simulator,id=$IOS_SIMULATOR_ID" -parallel-testing-enabled NO \
  -only-testing:PilotUITests/PilotUITests/testCaptureMobileDesignReference \
  -resultBundlePath "$out/ios.xcresult" test
xcrun xcresulttool export attachments --path "$out/ios.xcresult" --output-path "$out/ios"
swift infra/qa/compare-mobile.swift "$out" "$out/ios"
```

Each row reports mean grayscale structural similarity across 8×8 pixel tiles. Both screenshots are scaled to 400 pixels wide, aligned at the top and cropped to their common height. The comparison excludes the top 48 pixels and bottom 24 pixels. A score of 1 means matching luminance throughout the compared region. Shared empty space raises the score. Inspect the PNGs for color, typography, content and control differences.

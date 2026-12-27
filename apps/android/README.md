# Logos for Android

Open this directory as a project in Android Studio. Use JDK 17, Android SDK Platform 36 and an emulator or phone running Android 8 or later. The first build downloads the same Satoshi font used by the iOS app and checks its SHA-256 digest.

```sh
./gradlew assembleDebug testDebugUnitTest lintDebug
./gradlew installDebug
```

The regular pilot uses `app.withlogos.mobile` and the production Logos API. Android Studio's Run action opens the three-step introduction on a fresh install. Settings → View introduction replays it. After onboarding, sign in by email code or continue as a guest.

| Area | Android behavior |
| --- | --- |
| Home | Voluntary check-ins, streak, trailing week, resume reading, appearance, encouragement style and a Sunday evening reminder. Feelings and dates stay on the phone. |
| Read | Guest discoveries, personalized feed, reading topics, chapter view, likes, saved verses, sharing and offline Psalm 23. Android Keystore protects the session. |
| Bible study | From **Read**, browse books by testament and chapter, read with previous/next chapter, text size and (when the API has several) translation choices, and resume the last chapter. Search takes references such as `John 3:16` or `Ps 23` and words. Tap a verse to highlight it in five colors, add a note, copy or share. **Highlights & Notes** lists them newest first. Reading plans track checked-off days and the next unread day. Home shows the verse of the day. Highlights, notes and plan progress require sign-in. |
| Protection | Approve a DNS-only VPN to use Cloudflare for Families or the account-linked Logos resolver. Run the safe connection check from this screen. If sign-in expires, Cloudflare for Families takes over. Choose Use Logos DNS after signing in again to resume partner block counts. |
| Shield | Select installed apps or Android app categories and enable Logos app pause in Accessibility settings. The service receives window-state changes for the selected packages and cannot read screen contents. Selected domains and their subdomains can also be blocked locally while the DNS filter is active. |
| Accountability | Connect the phone automatically on sign-in, invite or respond to partners, choose block emails and protection-gap emails separately, share back, view agreed reports and revoke access. Guest pairing passes support an existing dashboard device. |

Android reserves the VPN slot for one service. Logos routes the system’s UDP DNS queries to a virtual nameserver and forwards them over HTTPS. The pilot handles A and AAAA lookups. TCP-only DNS clients need separate compatibility testing. Other IP traffic uses its existing route. A browser using a separate resolver can bypass device DNS. The custom pause screen applies to selected apps. Blocked HTTPS websites show the browser’s error screen. Background limits can delay the Sunday notification.

In **Protection**, open **Set up website filter** (or **Website filter settings** when enabled), then **Always-on VPN settings**, choose Logos and enable **Always-on VPN**. Leave **Block connections without VPN** off. Android can block ordinary internet traffic under that setting because only DNS uses the Logos tunnel.

Under **Protection → Accountability partner**, either person can opt into or withdraw from protection-gap emails for a connected agreement. The owner enables them on the phone to monitor. After both agree, the phone reports whether DNS and any selected app pauses are enabled. A confirmed disabled setting can trigger an email. After 48 hours without an update, the status is unknown. Android schedules background checks roughly every six hours when connected and can delay them.

In website filter settings, use **Set up a partner PIN** to protect filter removal, switching away from account DNS, and removing app, category, or domain selections. Keep the recovery code before handing the phone to your partner. The code removes the PIN locally. The phone owner retains control of Android Settings and uninstall.

## Test against a local API

Start the Logos API on the Mac at `127.0.0.1:3901` with a development database and test mail transport. Then run:

```sh
adb reverse tcp:3901 tcp:3901
./gradlew -PlocalApi=true installDebug
adb shell am start -n app.withlogos.mobile.local/app.withlogos.reader.ReaderActivity
```

If the API runs on another port, forward it instead, for example `adb reverse tcp:3901 tcp:3001`. The local debug variant has a separate application ID and account storage. The release build always uses the hosted HTTPS API. To exercise account-linked DNS, configure the API to issue a device resolver URL with a certificate the phone trusts.

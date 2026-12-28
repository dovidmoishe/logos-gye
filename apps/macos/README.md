# Logos for Mac

A native macOS study app for Logos: read and search the Bible, highlight and annotate verses, follow reading plans, and keep the verse of the day in the menu bar. It uses the same `/api/reading` endpoints and email sign-in as the iPhone app, and compiles the iPhone app's shared client (`apps/ios/Shared/StudyAPI.swift`) by reference.

macOS 14 or later. SwiftUI, Swift 5 language mode, no third-party dependencies.

## Features

- **Study window** (`NavigationSplitView`). The sidebar has Today, Search, Highlights & Notes, Reading Plans, Saved, and the Bible split by testament.
  - **Partners** shows invitations, who can see your report, people you support, weekly grouped counts, and email permissions. Use the share sheet to reach out. Nothing is sent automatically by the share buttons. Owners enable protection alerts from their reporting phone.
  - **Vulnerable hours** in Partners schedules up to 12 local reminders. Choose every day or a specific weekday and a local time. Clicking a reminder opens Partners. Notifications require permission on this Mac and do not sync to other devices.
  - **Today**: verse of the day (read, copy, share, open in a new window), today's chapters from each plan in progress with Mark Complete, and Continue reading.
  - **Chapter reader**: serif type with KJV supplied words in italics, previous and next chapter (⌘[ and ⌘], toolbar buttons and links at the end of the chapter), text size (⌘+, ⌘−, ⌘0, toolbar), and a translation picker that appears once the API serves more than one translation.
  - **Selecting verses**: click a verse, ⌘-click or ⇧-click to select several, ↑/↓ to move, ⇧↑/⇧↓ to extend. Keys 1–5 highlight in five colours, Delete removes the highlight, Return toggles the inspector, Esc clears the selection, and ⌘C copies the passage with its reference.
  - **Inspector** (`.inspector`, ⌥⌘I): highlight swatches and a private note (⌘↩ saves; an edited note also saves when you select another verse), plus copy, share and save.
  - **Context menu**: highlight, add or edit a note, copy, copy reference, share, save or unsave, open in a new window.
  - **Go to Passage** (⌘L): a type-ahead sheet that takes "John 3:16", "ps 23", "1 Cor 13:4-7" or plain words. ⇧⌘F goes to Search.
  - **Highlights & Notes**: filter by colour or notes, filter by text, jump to the verse, delete.
  - **Reading Plans**: browse all plans, preview any plan, start or leave one, tick days off, and open each day's chapters.
  - **Saved**: verses saved here or in the iPhone feed (`GET /api/reading/library`). Saving and unsaving go through `POST /api/reading/interactions`, as on iPhone.
- **Multiple windows**: "Open in New Window" on chapters, books, verses and search results, plus ⇧⌘N for the current chapter. Each window is a `WindowGroup(for: StudyWindowValue)`, a Codable chapter ref with a unique token, so two windows can show the same chapter. ⌘N opens a blank study window, and windows reopen on their chapter after relaunch.
- **Menu bar extra** (window style): verse of the day with Copy and Open in Logos, today's plan reading, and a quick passage lookup. You can turn it off in Settings › General. The app keeps running after its last window closes, so the menu bar extra and hotkey stay available.
- **Global quick lookup** (⌥⌘L, or ⌘K inside the app): a floating Spotlight-style panel. It uses Carbon `RegisterEventHotKey`, which needs no Accessibility permission and works in the sandbox. You can turn it off in Settings, and Settings warns if another app already holds the shortcut.
- **Account**: email plus six-digit code sheet. The session lives in the Keychain, and you can sign out from the app menu or Settings. A 401 on a personal request clears the session. Guests can browse, read, search and see the verse of the day. Personal features show a sign-in prompt.
- **Settings** (⌘,): Account, Reading (appearance, text size with preview, translation) and General (menu bar extra, hotkey).
- Loading, empty and error states with Try Again everywhere, dark mode, VoiceOver labels and actions on verses, and keyboard navigation throughout.

- **Protection** (sidebar): whole-Mac website filtering through encrypted DNS, like the iPhone. Choose Logos DNS (signed in, counts toward agreed partner reports) or Cloudflare for Families (private, works as a guest). After turning it on, approve Logos under System Settings › Network › Filters. Signed-in Macs register under Devices as "Mac" and can save connection checks. Signing out switches a Logos DNS configuration back to the family filter. Builds without the DNS Settings entitlement show an explanation instead of the controls.

## Run

```sh
open apps/macos/LogosMac.xcodeproj      # then Run the LogosMac scheme
```

Debug builds talk to the local API at `http://127.0.0.1:3001`. Start it with the workspace's usual `npm` scripts and the seeded Postgres. Release builds read `LOGOS_READER_API` (default `https://app.withlogos.app`) into `ReaderAPIOrigin` in Info.plist and accept HTTPS only. Info.plist goes through the preprocessor, so the ATS exception for `127.0.0.1` and `localhost` exists in Debug only.

From the command line:

```sh
xcodebuild -project apps/macos/LogosMac.xcodeproj -scheme LogosMac -configuration Debug build CODE_SIGNING_ALLOWED=NO
xcodebuild -project apps/macos/LogosMac.xcodeproj -scheme LogosMac -configuration Release build CODE_SIGNING_ALLOWED=NO
xcodebuild -project apps/macos/LogosMac.xcodeproj -scheme LogosMac test CODE_SIGNING_ALLOWED=NO
```

`LogosMacTests` decodes API fixtures through the shared models and checks reference formatting, KJV italics, search emphasis and plan progress.

### Debug launch arguments

These are compiled into Debug builds only. They're for screenshots and checks without UI scripting:

| Argument | Effect |
| --- | --- |
| `-LogosDebugAccessToken logos_… -LogosDebugEmail you@example.com` | Use a minted local session for this launch, without touching the Keychain |
| `-LogosDebugChapter 43.3.16` | Open John 3 with verse 16 selected |
| `-LogosDebugSection today\|search\|annotations\|plans\|saved`, `-LogosDebugSearch "words"` | Start on a section or search |
| `-LogosDebugInspector YES`, `-LogosDebugLookup YES`, `-LogosDebugQuickLookup YES`, `-LogosDebugSettings YES` | Open the inspector, the ⌘L sheet, the ⌥⌘L panel, or Settings |
| `-LogosDebugMenuBarPreview YES` | Show the menu bar extra's content in a normal window |
| `-appearance light\|dark` | Override the appearance preference |

You can mint a local session the way `apps/api/test/study-http.test.cjs` does: add rows to `users`, `accounts` (`supabase:<id>`) and `account_sessions` (the sha256 hex of a `logos_…` token). Without SMTP configured, the local API can't deliver OTP emails.

## Regenerate the project

`project.yml` is the source of truth. `LogosMac.xcodeproj` is committed so the app opens without extra tools.

```sh
cd apps/macos && xcodegen generate
```

The project references these files in `apps/ios/` instead of copying them: `Shared/StudyAPI.swift`, `Pilot/Fonts/Urbanist-SemiBold.ttf` plus its `OFL.txt`, and the six `horizon_*.jpg` images. If any of them is renamed, update `project.yml`. The Mac app icon (a rounded tile made from the iPhone icon) and `BrandMark` live in `LogosMac/Assets.xcassets`. Satoshi isn't bundled. The Mac app uses the system font for interface text, Urbanist for display titles and New York (serif) for Scripture.

## Signing, notarization and distribution

The project signs ad hoc ("Sign to Run Locally"), with Hardened Runtime and App Sandbox (`com.apple.security.network.client` only) on. Before shipping:

1. **Register the bundle id.** `org.logosgye.mac` is a placeholder. Register the real id in the team's Developer account, then set `PRODUCT_BUNDLE_IDENTIFIER` and `DEVELOPMENT_TEAM` in `project.yml`.
2. **Pick a channel.**
   - **Developer ID (direct download)**: sign with a *Developer ID Application* certificate, archive, notarize with `xcrun notarytool submit … --wait`, then `xcrun stapler staple`. Ship as a DMG or zip. Updates are yours to deliver (for example with Sparkle, which would need an extra sandbox exception for its XPC installer).
   - **Mac App Store**: sign with *Apple Distribution*, use a Mac App Store provisioning profile, upload through Xcode Organizer or `xcrun altool`/Transporter, and fill in the privacy nutrition label. Sandbox is mandatory, and the current entitlements already meet that. Reuse the iPhone app's App Store Connect record (universal purchase) or create a separate macOS one.
3. **Keychain.** Signed builds store the session in the data protection keychain (`kSecUseDataProtectionKeychain`). Unsigned builds lack the entitlement for it, so they fall back to the login keychain. Each unsigned or ad-hoc rebuild has a new code hash, so macOS may show a Keychain prompt when an old build's item is read. Team-signed builds don't have this problem.
4. **Protection.** Signing lives in `Signing.xcconfig`. By default builds are ad hoc and use `LogosMac.entitlements`, so filtering shows as unavailable. To build with filtering, sign in to the team's Apple account in Xcode › Settings › Accounts, copy `Signing.local.example.xcconfig` to `Signing.local.xcconfig` (ignored by git) and build. Xcode then registers `org.logosgye.mac` and adds DNS Settings to its profile. The local file switches to `LogosMacProtection.entitlements` (`com.apple.developer.networking.networkextension` = `dns-settings`). Release distribution needs the same entitlement in the Developer ID or Mac App Store profile.

## Untested or known gaps

- The **email OTP flow** was never exercised end to end: the local API had no SMTP, so codes couldn't be delivered. Signed-in features were checked with a session minted in the local database (`-LogosDebugAccessToken`). The sheet sends `POST /api/auth/otp` and then `/api/auth/verify`, as iOS does.
- The **real Keychain save after sign-in** (data protection keychain on a signed build) is untested. Only the unsigned login-keychain read path was exercised.
- **The menu bar extra and the ⌥⌘L hotkey were not driven by real clicks or keystrokes.** UI scripting isn't permitted on the build machine. Their content was rendered and inspected through the debug launch arguments. The hotkey registers without error, but actually pressing it was never tested.
- Sandbox behaviour was only checked at compile time, because unsigned builds don't apply entitlements at runtime.
- **Protection has not run on a real Mac yet.** It compiles and shows the unavailable state in unsigned builds, but turning the filter on, the System Settings approval step, Logos DNS and saved checks all need the team-signed build described above.
- The **translation picker** stays hidden locally because only the KJV is seeded.
- Light and dark mode were checked visually. VoiceOver labels exist but were not walked through with VoiceOver on.

# Gochano Life (গোছানো লাইফ) — Play Store & App Store checklist

What is already done in the code, and what **you** still have to decide or do. Nothing here has been
submitted or tested on a store; treat the policy notes as a starting point and re-check the current
store rules before submitting (they change).

## 0. Already built into the app

| Requirement | Where |
|---|---|
| In-app **account deletion** (Apple 5.1.1(v), Google Play) | Settings → Data & privacy → *Delete account* / *Delete all my data* (types `DELETE`, calls `DELETE /user/me`) |
| **Privacy Policy** + **Terms** links | Settings → Data & privacy; open `LEGAL_BASE_URL/privacy` and `/terms` (the website hosts them) |
| Terms acceptance when creating an account | Create-account sheet (required checkbox) |
| Data export | Settings → *Export my data* (JSON via the share sheet) |
| Support / feedback / rate / share | Settings → Help & feedback (`SUPPORT_EMAIL`, store URLs) |
| App name **Gochano Life**, app icon (adaptive on Android) | `android/.../AndroidManifest.xml`, `ios/Runner/Info.plist`, `assets/icon/` |
| Release builds **block cleartext (http)** traffic | `usesCleartextTraffic` now only in `android/app/src/debug` and `profile` |
| Release signing scaffold | `android/app/build.gradle.kts` reads `android/key.properties` (ignored by git) |

## 1. Things you must decide / do yourself

### 1.1 Unique app ID (do this BEFORE the first upload — it can never change afterwards)
Done: the package is **`com.shomoymoto.app`** (Android `namespace` + `applicationId`, Kotlin folder `kotlin/com/shomoymoto/app/`, iOS/macOS bundle id). It can never change after the first upload.
- iOS: Xcode → Runner target → *Bundle Identifier* (`PRODUCT_BUNDLE_IDENTIFIER` in `ios/Runner.xcodeproj/project.pbxproj`; the `RunnerTests` ones too)
- **Google sign-in (Firebase):** register the Android app in Firebase console with the *new* package name + your SHA-1/SHA-256 (debug *and* release/Play-signing), then use that app's new `appId` in `FIREBASE_ANDROID_APP_ID` (see 1.3b). The notification receivers in the manifest are plugin classes — they do **not** change with the app ID.

### 1.2 Android signing key
```bash
keytool -genkey -v -keystore ~/shomoymoto-upload.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```
Create `android/key.properties` (already git-ignored — never commit it or the `.jks`):
```
storePassword=...
keyPassword=...
keyAlias=upload
storeFile=/absolute/path/to/shomoymoto-upload.jks
```
Without this file, release builds fall back to the debug key (fine locally, **not accepted by Play**). Back up the keystore; enrol in *Play App Signing*.

### 1.3 Version
`pubspec.yaml` → `version: 1.0.0+1` (name+build). Increase the `+N` for every upload.

### 1.3b Google sign-in through Firebase (one-time setup, Firebase project `todo-6a0f8`)
The app signs in with Google via **Firebase Authentication** (browser-based provider flow — no `serverClientId` / OAuth client IDs in the code). Until this is set up, the Google button just shows a "needs setup" dialog; email + password and guest mode keep working.
1. **Firebase console → Authentication → Get started → Sign-in method → Google → Enable** (choose a support email).
2. **Project settings → Your apps → Add app → Android**: package name = your final app ID, add your **SHA-1 and SHA-256** (debug key: `cd android && ./gradlew signingReport`; later also the release keystore and the Play App-Signing key from Play Console → App integrity). Add an **iOS** app too if you ship iOS.
3. Open the generated `google-services.json` and pass three values to the build (no gradle plugin or json file is needed in the project):
   - `FIREBASE_API_KEY` ← `client[0].api_key[0].current_key`
   - `FIREBASE_ANDROID_APP_ID` ← `client[0].client_info.mobilesdk_app_id`
   - `FIREBASE_MESSAGING_SENDER_ID` ← `project_info.project_number`
   - iOS: `FIREBASE_IOS_APP_ID` (+ optional `FIREBASE_IOS_BUNDLE_ID`) from the iOS app's `GoogleService-Info.plist`. `FIREBASE_PROJECT_ID` defaults to `todo-6a0f8`.
4. Backend: put the service-account JSON in `FIREBASE_SERVICE_ACCOUNT_JSON` (or keep it git-ignored at `backend/src/config/services-account.json` locally). **Rotate the key if it was ever committed or pushed.**
5. Test on a real device: tap *Google* in Settings → pick an account → you are signed in and (from a guest) your tasks moved over.

### 1.4 Production backend and build-time settings
- Deploy the backend behind **HTTPS** (release builds refuse plain http). Set production `DATABASE_URL`, a long random `JWT_SECRET`, and the Firebase service account as `FIREBASE_SERVICE_ACCOUNT_JSON` (never ship or commit the JSON file). Restrict the Atlas network access list.
- Build with real values (the in-code defaults are placeholders, **not real addresses**):
```bash
flutter build appbundle --release \
  --dart-define=API_URL=https://api.yourdomain.com/api/v1 \
  --dart-define=LEGAL_BASE_URL=https://yourdomain.com \
  --dart-define=SUPPORT_EMAIL=support@yourdomain.com \
  --dart-define=FIREBASE_API_KEY=AIza... \
  --dart-define=FIREBASE_ANDROID_APP_ID=1:1234567890:android:abcdef \
  --dart-define=FIREBASE_MESSAGING_SENDER_ID=1234567890 \
  --dart-define=FIREBASE_IOS_APP_ID=1:1234567890:ios:abcdef \
  --dart-define=PLAY_STORE_URL=https://play.google.com/store/apps/details?id=YOUR.ID \
  --dart-define=APP_STORE_URL=https://apps.apple.com/app/idXXXXXXXXXX

flutter build ipa --release   # same --dart-define flags; needs Xcode + Apple Developer account + signing set up
```
- Host the web app so `LEGAL_BASE_URL/privacy` and `/terms` are **public without login**, and fill in the placeholders (company name, contact e-mail, jurisdiction) on those pages. Have them reviewed — they are templates, not legal advice.

### 1.5 ⚠️ Apple review risk: Sign in with Apple
Guideline 4.8: an app that offers a third-party login (Google) must also offer an equivalent privacy-preserving login (normally **Sign in with Apple**). The iOS build currently offers Google, so it may be **rejected**. Pick one:
1. Add Sign in with Apple (needs Apple Developer capability, `sign_in_with_apple` package, backend endpoint), **or**
2. Hide the Google button on iOS (email + password and guest mode remain).
This is not implemented — your decision.

### 1.6 ⚠️ Google Play: exact alarms
Done: `USE_EXACT_ALARM` was removed; only `SCHEDULE_EXACT_ALARM` is declared. (Background: Play only allows `USE_EXACT_ALARM` for alarm-clock/timer and calendar-style apps and asks you to justify it in the Play Console *Permissions declaration*; a to-do reminder app may be challenged. Safer path: keep `SCHEDULE_EXACT_ALARM` (the app already asks the user and falls back to inexact alarms) and delete the `USE_EXACT_ALARM` line unless you declare the app as an alarm/calendar-type app.) `POST_NOTIFICATIONS` (Android 13+) is requested at runtime; `RECEIVE_BOOT_COMPLETED` re-schedules alarms after a reboot.

`USE_FULL_SCREEN_INTENT` (full-screen alarm for urgent tasks and Sehri): on Android 14+ Play only grants it by default to apps whose core function is an **alarm clock or calling**, and you must fill in the *Full-screen intent* declaration in Play Console → App content. Declare it as alarm functionality ("alarm-style reminders the user sets for a time, incl. a wake-up Sehri alarm"). If Play does not grant it, the app keeps working: alarms ring as normal heads-up notifications, and Settings → Full-screen alarm shows "Needs permission" and opens the system page where the user can allow it.

### 1.7 Account deletion URL
Play's Data-safety form asks for a **web page** where users can request deletion. Point it to the website's Settings → Delete account (or a short page explaining the in-app steps + your support e-mail).

### 1.8 iOS notes
- Only **local** notifications are used (no APNs/push, no server keys). iOS keeps at most 64 pending local notifications; the app schedules the 60 soonest.
- Add `ITSAppUsesNonExemptEncryption = NO` to `Info.plist` if the app uses only standard HTTPS (usual answer for export compliance).
- The app also runs on iPad by default; either provide iPad screenshots or restrict the target to iPhone in Xcode.

## 2. Data safety (Google Play) / App privacy (Apple) — answers for what the app really collects

Collected by the developer's own backend (MongoDB Atlas). **No ads, no advertising ID, no tracking, nothing sold or shared with third parties.** Service providers that process data on our behalf (hosting, MongoDB Atlas, Firebase for Google sign-in, the email provider, Sentry on the server) are not "sharing" under Play's definition.

| Data | Why | Required? | Linked to user | Encrypted in transit | Deletable |
|---|---|---|---|---|---|
| **Email address** | Account / sign-in | Only for accounts (not guests) | Yes | Yes (HTTPS) | Yes — in app & website |
| **Name** | Account display | Account (guests are just "Guest") | Yes | Yes | Yes |
| **Profile photo URL** | Shown in Settings | Optional — only with Google sign-in | Yes | Yes | Yes |
| **User content: tasks & goals** (titles, notes, dates, priority, reminders, prayer anchors) | Core functionality, sync | Yes | Yes | Yes | Yes |
| **App-generated random device ID** (guest sign-in credential) | Keep a guest's data on their device | Yes | Yes | Yes | Yes |
| **App interactions** — anonymous usage counts (e.g. "task created") with a random install id | Improve the app | **Optional — off until the user opts in** (Settings) | No | Yes | Yes (opt out deletes the id; events kept ≤ 24 months) |
| Passwords | Stored only as a salted bcrypt hash | Accounts | — | Yes | Yes |

Not collected: location (prayer times use the district the user picks, stored only on the phone), contacts, photos, audio. **Microphone:** voice input is turned into text by the phone's own speech service (Google); the app never records or uploads audio — only the resulting text, if the user saves it as a task. District, prayer settings, Ramadan settings and widget data stay on the device.

- **Play Console → Data safety:** collected = Personal info (Name, Email address), Photos and videos → none (profile photo is a URL: declare under Personal info → Other info), App activity (Other user-generated content; App interactions — optional), Device or other IDs. Shared = **No**. Processed ephemerally = No. Encrypted in transit = **Yes**. Users can request deletion = **Yes** (in-app and at the account deletion URL).
- **App Store Connect → App Privacy:** Contact Info (Email, Name), User Content (Other user content), Identifiers (User ID) — linked, App Functionality; Usage Data (Product Interaction) — not linked, Analytics, optional. **Not used to track** → "Data not used to track you".
- **Content rating:** no violence, sexual content, gambling, user-to-user communication or location sharing. Expected: Google *Everyone* / Apple *4+*.

## 3. Store listing

The full Bangla + English listing text, screenshot list with captions, feature-graphic idea and the other Play Console answers are in **STORE_LISTING.md**. Production server setup: **backend/deploy/README.md**. Release build: `bash scripts/build-release.sh` (needs `android/key.properties` and `release.env`).

## 4. Store assets
- **Play:** icon 512×512 PNG (use `assets/icon/icon.png` scaled), feature graphic 1024×500, 2–8 phone screenshots (16:9 or 9:16, 320–3840 px per side).
- **Apple:** 1024×1024 icon (already generated, no alpha), iPhone screenshots for the required sizes (6.9" and 6.5" classes) and iPad if you keep iPad support. Check App Store Connect for the exact current pixel sizes.

## 5. Pre-submission test list
- [ ] Fresh install → guest session starts, tasks save, alarm rings with the app **closed** and screen locked (Android + iPhone, real devices).
- [ ] Notification **Snooze** buttons work from the lock screen; "Send test alarm" works.
- [ ] Android 13+: notification permission prompt; Android 12+/14: exact-alarm permission flow; reboot → alarms still fire.
- [ ] Home-screen widgets: add both from the launcher's widget list (Bangla names); "আজকের কাজ" shows today's tasks and updates after a change in the app; "+ নতুন" opens the new-task form; the prayer widget marks the next prayer and moves on after it passes and at midnight without opening the app (check on Tecno/Xiaomi launchers too); dark mode looks right.
- [ ] Full-screen alarm: an urgent task and the Sehri alarm open the alarm screen on a locked phone (screen turns on); Done / Snooze / Stop work; after closing, the phone is locked again (the app is not reachable without unlocking). Android 14: permission off → heads-up only + "Needs permission" in Settings.
- [ ] Create account (terms checkbox required) → tasks stay → sign in on a second device → data matches.
- [ ] Google sign-in (Firebase) works with the **release** signing SHA-1 (Play-signing SHA-1 too), from a guest (tasks come along) and from a signed-out device.
- [ ] Settings → Export my data opens the share sheet; Delete account really removes the account (log in again fails, data gone).
- [ ] Privacy Policy / Terms / Contact / Rate / Share open correctly with the production `--dart-define` values.
- [ ] Release build talks to the **HTTPS** backend (no http); airplane-mode shows the friendly error, not a crash.
- [ ] Light + dark mode, small phone (360 dp) and large font sizes look right.
- [ ] `flutter analyze` and `flutter test` are clean; `flutter build appbundle --release` / `flutter build ipa` succeed.

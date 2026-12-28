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
| Exact alarms without `USE_EXACT_ALARM` | `SCHEDULE_EXACT_ALARM` only; asked for on the onboarding card, the Today banner and Settings → Alarm reliability; inexact fallback until allowed (§ 1.6) |
| Cloud backup / device transfer leave out sign-in data | `res/xml/data_extraction_rules.xml` (Android 12+) and `res/xml/backup_rules.xml` (older): all SharedPreferences excluded (login token, device id, guest secret, Firebase Auth state). Trade-off: after a restore the user signs in again and settings start from the defaults; account data comes back from the server |
| Crash reporting (optional) | Sentry, only when the build has `SENTRY_DSN` (release.env); privacy settings in `lib/services/monitoring.dart` |
| Ibadat review gate | `meta.reviewed_by` / `meta.reviewed_on` in `assets/ibadat/ibadat.json` (set in `tool/ibadat_gen.py`); until set, the hub and every dua say the content awaits a scholar's review |

## 1. Things you must decide / do yourself

**Short list before the first production release** (details in the sections below):
- [ ] Upload keystore + `android/key.properties` (§ 1.2) — keep two backups of the `.jks` and its passwords.
- [ ] Enrol in Play App Signing, then copy **both** the upload key's and the **Play App Signing key's SHA-1 and SHA-256** (Play Console → Test and release → App integrity → App signing) into Firebase → Project settings → the Android app. Without the Play key's fingerprints Google sign-in fails in builds installed from Play.
- [ ] `release.env` filled in (copy `release.env.example`), incl. `SENTRY_DSN` if you want crash reports (§ 1.4b).
- [ ] **Closed testing first** (new personal developer accounts): at least **12 testers opted in for 14 days in a row** before Play lets you apply for production. Invite ~15–20 people so drop-outs don't reset the count; ask them to use alarms, voice, Ibadat, হিসাব and ধার-দেনা for real.
- [ ] Reviewer access (App content → App access): "All features work without an account (guest mode)" + a working e-mail/password test account on the production server for the sign-in and sync paths.
- [ ] Account deletion URL: `https://<your domain>/delete-account` (§ 1.7) — check it opens without login on the live site.
- [ ] Declarations in App content: full-screen intent (§ 1.6), Data safety (§ 2), Financial features (STORE_LISTING.md), content rating, target audience, ads = none.
- [ ] Ibadat sign-off by a qualified alim, then set `reviewed_by` / `reviewed_on` in `tool/ibadat_gen.py` and regenerate both JSON copies (§ 1.9).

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

### 1.4b Crash reporting (Sentry, optional)
Put the DSN in `release.env` → `SENTRY_DSN=https://…@….ingest.sentry.io/…`; `scripts/build-release.sh` passes it as a dart-define (it prints a note when it is empty). Without it Sentry is never started and nothing is sent. Settings (`lib/services/monitoring.dart`): errors only (sample rate 1.0, no performance traces, no sessions), no default PII, no screenshots or view hierarchy, user reduced to an opaque id, breadcrumbs without data, e-mails/tokens scrubbed from messages. Release builds are obfuscated: upload `build/symbols/` to Sentry (e.g. `sentry-cli debug-files upload build/symbols`) after every release so stack traces are readable. If you turn it on, declare **Crash logs** in Data safety (§ 2).

### 1.5 ⚠️ Apple review risk: Sign in with Apple
Guideline 4.8: an app that offers a third-party login (Google) must also offer an equivalent privacy-preserving login (normally **Sign in with Apple**). The iOS build currently offers Google, so it may be **rejected**. Pick one:
1. Add Sign in with Apple (needs Apple Developer capability, `sign_in_with_apple` package, backend endpoint), **or**
2. Hide the Google button on iOS (email + password and guest mode remain).
This is not implemented — your decision.

### 1.6 Google Play: exact alarms and full-screen alarms
**Exact alarms.** The manifest declares only **`SCHEDULE_EXACT_ALARM`** (all Android versions); `USE_EXACT_ALARM` is **not** used (Play reserves it for apps whose core function is an alarm clock or calendar, and asks for a declaration). `SCHEDULE_EXACT_ALARM` needs **no Play Console declaration**. What the user sees:
- Android 12 and older (and phones that still grant it): nothing — exact alarms just work.
- Android 13+ fresh installs: the permission is **off** until the user turns on *Alarms & reminders* for the app. The app asks with a sentence on why, never by surprise: the onboarding permission card ("ঠিক সময়ে অ্যালার্ম"), a compact **Today banner** ("ঠিক সময়ে বাজাতে অনুমতি দিন" — shown only when at least one reminder or prayer alarm is set; closing it hides it for 7 days), and Settings → Alarm reliability. Each opens the system *Alarms & reminders* page for the app. When the user comes back with it allowed, the banner disappears and all alarms are scheduled again as exact.
- Until then alarms are scheduled **inexactly** (they still ring, possibly a few minutes late).
`POST_NOTIFICATIONS` (Android 13+) is requested at runtime; `RECEIVE_BOOT_COMPLETED` re-schedules alarms after a reboot.

**Full-screen intent.** `USE_FULL_SCREEN_INTENT` (full-screen alarm over the lock screen): on Android 14+ Play grants it by default only to apps whose core function is an **alarm clock or calling**, and you must fill in **Play Console → App content → Full-screen intent permission**. Choose the alarm use case and paste:

> **Declaration text (paste into Play Console):**
> Gochano Life is a reminder and alarm app. Users set a time for each task, and the app rings an alarm at that time — like an alarm clock — so medicine, bills and appointments are not missed even when the phone is locked or in a pocket. It also offers a Sehri wake-up alarm during Ramadan (before dawn, when the user is asleep) and optional alarms for each daily prayer. The full-screen intent is used only to show the ringing alarm over the lock screen with Stop, Snooze and Done buttons, at a time the user chose. It is never used for ads, promotions or other notifications. Users can limit full-screen alarms to important tasks, or switch them off completely, in Settings → Full-screen alarm; alarms then appear as normal notifications.

If Play does not grant it, the app keeps working: alarms ring as heads-up notifications, and Settings → Full-screen alarm shows "Needs permission" and opens the system page where the user can allow it.

### 1.7 Account deletion URL
Play's Data-safety form asks for a **web page** where users can request deletion: **`https://<your domain>/delete-account`** (public, no login; Bangla `/delete-account/bn`). It explains the in-app steps (Settings → Data & privacy → Delete account), the website steps and the e-mail fallback.

### 1.8 iOS notes
- Only **local** notifications are used (no APNs/push, no server keys). iOS keeps at most 64 pending local notifications; the app schedules the 60 soonest.
- Add `ITSAppUsesNonExemptEncryption = NO` to `Info.plist` if the app uses only standard HTTPS (usual answer for export compliance).
- The app also runs on iPad by default; either provide iPad screenshots or restrict the target to iPhone in Xcode.

### 1.9 Ibadat content review
The Arabic texts, pronunciations, translations and rules in `assets/ibadat/ibadat.json` were drafted with an AI assistant (`meta.review`). Until a qualified alim has checked them, the Ibadat hub and every dua page say: "এই অংশের আরবি ও অর্থ এখনো আলেমের যাচাইয়ের অপেক্ষায় — সন্দেহ হলে কোনো আলেমের কাছে মিলিয়ে নিন।" After the review, set `reviewed_by="<name as it should appear>"` and `reviewed_on="YYYY-MM-DD"` in `tool/ibadat_gen.py` (meta) and run, from the repo root:
`python3 app/tool/ibadat_gen.py app/assets/ibadat/ibadat.json frontend/src/content/ibadat.json` — the app and website then show "যাচাই করেছেন: {name}, {date}".

## 2. Data safety (Google Play) / App privacy (Apple) — answers for what the app really collects

Collected by the developer's own backend (MongoDB Atlas). **No ads, no advertising ID, no tracking, nothing sold or shared with third parties.** Service providers that process data on our behalf (hosting, MongoDB Atlas, Firebase for Google sign-in, the email provider, Sentry for crash reports) are not "sharing" under Play's definition.

| Data | Why | Required? | Linked to user | Encrypted in transit | Deletable |
|---|---|---|---|---|---|
| **Email address** | Account / sign-in | Only for accounts (not guests) | Yes | Yes (HTTPS) | Yes — in app & website |
| **Name** | Account display | Account (guests are just "Guest") | Yes | Yes | Yes |
| **Profile photo URL** | Shown in Settings | Optional — only with Google sign-in | Yes | Yes | Yes |
| **User content: tasks & goals** (titles, notes, dates, priority, reminders, prayer anchors) | Core functionality, sync | Yes | Yes | Yes | Yes |
| **Financial info → Other financial info**: expenses (amount, category, note, date) and ledger entries (amounts lent/borrowed/settled, notes, dates **and the names of other people the user types in**) | App functionality (the user's own totals and lists) | Optional — only if the user uses হিসাব / ধার-দেনা | Yes | Yes | Yes — in app & website; also removed with the account |
| **User content: notes** (title, text, checklist items, colour, pinned, created/edited times) | Core functionality, sync | Optional — only if the user writes notes | Yes | Yes | Yes — in app & website; also removed with the account and included in Export |
| **App-generated random device ID** (guest sign-in credential) | Keep a guest's data on their device | Yes | Yes | Yes | Yes |
| **App interactions** — anonymous usage counts (e.g. "task created") with a random install id | Analytics (improve the app) | **Optional — off until the user opts in** (Settings) | No | Yes | Yes (opt out deletes the id; events kept ≤ 24 months) |
| **Crash logs** (+ Diagnostics: device model, OS, app version) — **only if the build has a `SENTRY_DSN`** | App functionality / fixing crashes | Yes when enabled (automatic) | No (at most an opaque id; no e-mail, name or task text) | Yes | Kept per Sentry's retention |
| Passwords | Stored only as a salted bcrypt hash | Accounts | — | Yes | Yes |

**Not collected:**
- **Location** — neither precise nor approximate. Prayer times use the district the **user picks by hand**; it stays on the phone. The Qibla compass uses the phone's compass sensor and the chosen district — no GPS, no location permission in the manifest.
- **Audio / voice** — "Speak a task" uses the phone's **system speech-recognition service** (Android `SpeechRecognizer`, usually Google). The app never records, stores or uploads audio; it only receives the recognised text, and that text leaves the phone only if the user saves it as a task. (The app does not force on-device recognition, so the system service — not Gochano Life — may process the audio on its own servers, under the user's agreement with that service. This is not collection by the app for Data safety purposes.)
- Contacts, photos, files, calendar, SMS, health, web history. District, prayer settings, Ramadan settings, tasbih counts, favourites and widget data stay on the device.

- **Play Console → Data safety:** collected = Personal info (Name, Email address; profile photo URL under Other info), **Financial info (Other financial info)**, App activity (Other user-generated content — tasks, goals, notes; App interactions — optional), Device or other IDs, and — only if Sentry is on — App info and performance (Crash logs, Diagnostics). Location = **No**. Audio = **No**. Shared = **No**. Processed ephemerally = No. Encrypted in transit = **Yes**. Users can request deletion = **Yes** (in-app and at `https://<your domain>/delete-account`). Purposes: App functionality and Account management for everything; Analytics for App interactions.
- **App Store Connect → App Privacy:** Contact Info (Email, Name), User Content (Other user content), Financial Info (Other financial info), Identifiers (User ID) — linked, App Functionality; Usage Data (Product Interaction) — not linked, Analytics, optional; Diagnostics (Crash data) — not linked, App Functionality, only with Sentry. **Not used to track** → "Data not used to track you".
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
- [ ] Android 13/14 **fresh install**: *Alarms & reminders* is off → onboarding card and the Today banner ("ঠিক সময়ে বাজাতে অনুমতি দিন") appear once a reminder exists; tapping opens the system page; allow it, come back → banner gone; a reminder 2 minutes ahead rings on the minute. With it denied, a reminder still rings (maybe a little late).
- [ ] Backup: Settings → Google → Backup → *Back up now*, uninstall, reinstall → the app starts signed out with default settings (no crash); signing in brings the data back.
- [ ] Ibadat: the "awaiting review" line shows under the hub and under a dua (or the reviewer's name once signed off).
- [ ] Home-screen widgets: add both from the launcher's widget list (Bangla names); "আজকের কাজ" shows today's tasks and updates after a change in the app; "+ নতুন" opens the new-task form; the prayer widget marks the next prayer and moves on after it passes and at midnight without opening the app (check on Tecno/Xiaomi launchers too); dark mode looks right.
- [ ] Full-screen alarm: an urgent task and the Sehri alarm open the alarm screen on a locked phone (screen turns on); Done / Snooze / Stop work; after closing, the phone is locked again (the app is not reachable without unlocking). Android 14: permission off → heads-up only + "Needs permission" in Settings.
- [ ] Create account (terms checkbox required) → tasks stay → sign in on a second device → data matches.
- [ ] Google sign-in (Firebase) works with the **release** signing SHA-1 (Play-signing SHA-1 too), from a guest (tasks come along) and from a signed-out device.
- [ ] Settings → Export my data opens the share sheet; Delete account really removes the account (log in again fails, data gone).
- [ ] Privacy Policy / Terms / Contact / Rate / Share open correctly with the production `--dart-define` values.
- [ ] Release build talks to the **HTTPS** backend (no http); airplane-mode shows the friendly error, not a crash.
- [ ] Light + dark mode, small phone (360 dp) and large font sizes look right.
- [ ] `flutter analyze` and `flutter test` are clean; `flutter build appbundle --release` / `flutter build ipa` succeed.

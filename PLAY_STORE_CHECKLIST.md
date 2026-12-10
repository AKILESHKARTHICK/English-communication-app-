# SpeakUp — Google Play Release & Store Listing Checklist

## 1. App Identity, Versioning & Signed Build
- **App Name**: `SpeakUp` (`android/app/src/main/AndroidManifest.xml`, `ios/Runner/Info.plist`)
- **Android Application ID**: `com.speakup.app` (`android/app/build.gradle.kts`)
- **Version**: `1.0.0+1` (`versionName: 1.0.0`, `versionCode: 1` in `pubspec.yaml`)
- **App Icon & Splash**:
  - Branded launcher icons (`mipmap-*` + Android 8+ adaptive vector `mipmap-anydpi-v26/ic_launcher.xml`)
  - 512x512 Play Store high-res icon: `assets/branding/speakup_icon_512.png`
  - Splash screen (`launch_background.xml` + `drawable-v21/launch_background.xml`) using `#1F3A5F`
- **Upload Keystore Signing**:
  - Keystore path (git-ignored): `android/app/speakup-upload-keystore.jks`
  - Properties file (git-ignored): `android/key.properties` (`keyAlias=speakup-upload`)
  - Upload certificate fingerprints:
    - **SHA-1**: `9D:CA:EE:95:56:D5:DE:02:DA:13:31:64:F2:C1:BC:3A:A1:55:52:EA`
    - **SHA-256**: `DE:30:A4:63:5B:30:1B:90:AC:AE:FC:E1:79:30:EA:F8:09:8F:65:39:2B:4C:EF:F7:93:08:8A:A2:A3:DC:0D:BD`
  - **Action**: Back up `speakup-upload-keystore.jks` and `android/key.properties` to encrypted password storage, enable **Play App Signing** in Play Console, and add the Play App Signing SHA-1 + Upload SHA-1 to Firebase Console -> Android App (`com.speakup.app`) for Google Sign-In.

---

## 2. Production Services Cutover (Before Uploading Production Track)
- [ ] Download `google-services.json` from Firebase Console and place it in `android/app/google-services.json`.
- [ ] Replace test AdMob App ID (`ca-app-pub-3940256099942544~3347511713` in `android/app/src/main/AndroidManifest.xml`) and banner IDs in `lib/core/ads/ad_mob_service.dart` with your production AdMob IDs.
- [ ] Deploy security rules and Cloud Functions:
  ```powershell
  firebase functions:secrets:set ANTHROPIC_API_KEY
  firebase deploy --only firestore:rules,storage,functions
  ```
- [ ] Configure Google Play Billing subscriptions (`speakup_premium_1m`, `speakup_premium_6m`, `speakup_premium_12m`) in RevenueCat (`premium` entitlement) and build the final store App Bundle with:
  ```powershell
  flutter build appbundle --release --dart-define=REVENUECAT_ANDROID_API_KEY=<your_public_rc_key>
  ```

---

## 3. Privacy Policy Points (Publish at Public HTTPS URL)
Ensure your hosted Privacy Policy clearly covers these points:
1. **Who We Are & Contact**: App name (`SpeakUp`), operator entity, and support email (`support@speakup.app`).
2. **Information Collected**:
   - Account & student profile: Full name, email address, age, school/college name, native language, learning goal, daily practice minutes, and optional profile photo.
   - Learning & assessment records: Placement/quiz scores, daily plans, streak history, Pronounce and Compare scores, and leaderboard rankings (`Friends`, `College`, `All India`).
   - Audio & speech transcripts: Live microphone input processed via on-device OS speech recognition (`speech_to_text`). SpeakUp stores speech transcripts and numeric pronunciation/fluency metrics for progress feedback (and not raw microphone recordings unless explicitly enabled in a future cloud speech integration).
   - AI Assistant messages: Text/voice prompts sent securely to Firebase Cloud Functions (`aiAssistant`) and Anthropic Claude API for language feedback; daily free usage counters stored in Firestore.
   - Subscriptions & Ads: Purchase receipts processed via Google Play Billing and RevenueCat; free tier displays **non-personalized, child-safe (G-rated)** AdMob banners.
3. **Children / Student Safety**: Non-personalized ads (`nonPersonalizedAds: true`, `MaxAdContentRating.g`, `AgeRestrictedTreatment.child`) with no behavioral cross-app ad tracking.
4. **Data Security & Retention**: TLS encryption in transit; Firebase Auth + Firestore/Storage rules enforce strict user ownership; data is retained only while the account is active.
5. **User Rights & Account Deletion**: In-app self-service deletion (**Profile -> Delete account**) plus web deletion request instructions.

---

## 4. Google Play Console — Data Safety Answers
Complete the Data Safety questionnaire with the following declarations:

- **Does your app collect or share any of the required user data types?** -> **Yes**
- **Is all user data collected by your app encrypted in transit?** -> **Yes** (HTTPS / TLS via Firebase, RevenueCat, AdMob)
- **Do you provide a way for users to request that their data is deleted?** -> **Yes** (In-app + web link)

| Category | Data Type | Collected / Shared | Ephemeral? | Required or Optional | Purpose |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **Personal info** | Name | Collected (Firebase Auth/Firestore) | No | Required | App functionality, Account management |
| **Personal info** | Email address | Collected (Firebase Auth) | No | Required | Account management, Auth, Password reset |
| **Personal info** | Other info (Age, College, Native language) | Collected (Firestore) | No | Required on onboarding (editable) | App functionality, Personalization (study plan, College leaderboard) |
| **Photos & videos** | Photos (Profile avatar) | Collected (Firebase Storage) | No | Optional | App functionality (profile display) |
| **Audio** | Voice or sound recordings | Processed (Live Mic via Android SpeechRecognizer) | Yes (on-device recognition; only text transcript saved in `speechAttempts`) | Optional (Speaking tab & Pronounce game) | App functionality (pronunciation & fluency scoring) |
| **App activity** | In-app search / interactions / user-generated content (Quiz & AI coach messages, Pronounce scores) | Collected (Firestore) | No | Required for core features | App functionality, Analytics, Leaderboard |
| **Financial info** | Purchase history | Collected & Shared (Google Play Billing / RevenueCat) | No | Optional (Premium upgrade) | App functionality (unlocking Premium, restoring purchases) |
| **App info & performance** | Crash logs & Diagnostics | Collected (Firebase Crashlytics & Analytics) | No | Required (Automatic) | Analytics, Stability monitoring |
| **Device or other IDs** | Advertising ID / Instance ID | Collected / Shared (AdMob non-personalized ads & FCM Push Token) | No | Optional / Free tier ads | Advertising (non-personalized child-safe only), Push notifications |

---

## 5. Google Play Account Deletion Requirements
Google Play requires apps with account creation to offer **both** in-app and external web account deletion:
1. **In-App Deletion (Implemented)**:
   - Located in **Profile -> Delete account** with explicit confirmation dialog.
   - Deletes Firebase Auth user, Firebase Storage avatar (`users/<uid>/profile_photo.jpg`), and Firestore user data (`users/<uid>`, `aiUsage`, `tests`, `speechAttempts`, `dailyPlans`, `pronounceRounds`, `progress/<uid>`, `leaderboard/<uid>`).
   - Security Rules also enforce owner-only delete rights in `firestore.rules` and `storage.rules`.
2. **Web Deletion URL (Store Listing Action)**:
   - Host a public webpage (e.g. `https://<your-domain>/delete-account`) matching your brand where users unable to access the app can submit a deletion request by email/form, and enter that URL in **Play Console -> App content -> Data safety -> Account deletion URL**.
   - Note in your Play Console form whether partial deletion (e.g., resetting profile without closing account) is not supported and deletion removes all data permanently within 30 days.

---

## 6. Play Console Store Content Declarations Summary
- **Ads**: Yes, my app contains ads (shown to free users only; hidden on Premium).
- **App Access**: Provide a reviewer test email/password in **App content -> App access** if reviewer tests gated AI or authenticated tabs.
- **Target Audience & Content Rating**: Complete IARC content rating questionnaire; mark AdMob **G-rated & child-safe non-personalized** compliance in Play Console.
- **Permissions Justification (AndroidManifest.xml)**:
  - `RECORD_AUDIO`: Speaking practice & Pronounce and Compare live scoring.
  - `POST_NOTIFICATIONS` / `RECEIVE_BOOT_COMPLETED` / `SCHEDULE_EXACT_ALARM`: Daily practice reminders, streak alerts, pending lesson nudges.
  - `INTERNET`: Firebase sync, AI Coach Cloud Function, RevenueCat billing, AdMob ads.

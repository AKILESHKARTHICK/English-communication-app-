# SpeakUp

English communication training app for students (Android first, iOS later).

## Tech Stack

- **Flutter** (Material 3, Dart null safety)
- **State Management**: Riverpod (`flutter_riverpod`)
- **Navigation**: `go_router` (`StatefulShellRoute.indexedStack` 5-tab shell)
- **Typography**: Poppins (`google_fonts`)
- **Backend (prepared, no hardcoded keys)**: Firebase Auth, Cloud Firestore, Firebase Storage, Firebase Cloud Messaging, Firebase Analytics, and Firebase Crashlytics

## Design Tokens

| Token | Value |
| --- | --- |
| Primary | `#1F3A5F` |
| Accent Teal | `#2A9D8F` |
| Highlight Orange | `#F4A261` |
| Background | `#F7F9FB` |
| Font Family | `Poppins` |
| Card Radius | `16` |

## Folder Structure

```text
lib/
├── core/
│   ├── constants/
│   │   ├── app_colors.dart
│   │   └── app_constants.dart
│   ├── firebase/
│   │   └── firebase_bootstrap.dart
│   ├── router/
│   │   └── app_router.dart
│   ├── theme/
│   │   └── app_theme.dart
│   └── utils/
│       └── app_utils.dart
├── features/
│   ├── home/ (data, domain, presentation)
│   ├── speaking/ (data, domain, presentation)
│   ├── test/ (data, domain, presentation)
│   ├── progress/ (data, domain, presentation)
│   └── profile/ (data, domain, presentation)
├── shared/
│   └── widgets/
│       ├── app_card.dart
│       ├── main_navigation_shell.dart
│       └── placeholder_screen_body.dart
└── main.dart
```

## Getting Started (Mock Mode — No Firebase Required)

SpeakUp initializes Firebase safely via `FirebaseBootstrap.initialize()` and automatically falls back to local mock repositories when Firebase config files are not yet present.

1. **Install dependencies**:
   ```bash
   flutter pub get
   ```
2. **Run static analysis & tests**:
   ```bash
   flutter analyze
   flutter test
   ```
3. **Run on an Android emulator or device**:
   ```bash
   flutter emulators --launch <emulator_id>
   flutter run
   ```

## Connecting Firebase (Android first, iOS later)

Do **not** hardcode API keys in Dart code. Use the official FlutterFire CLI or Firebase Console config files:

1. Create a Firebase project in the [Firebase Console](https://console.firebase.google.com/) and enable:
   - Authentication
   - Cloud Firestore
   - Cloud Storage
   - Cloud Messaging (FCM)
   - Google Analytics & Crashlytics
2. Install and run the FlutterFire CLI:
   ```bash
   dart pub global activate flutterfire_cli
   flutterfire configure
   ```
   - Alternatively, place `google-services.json` in `android/app/` (Android) and `GoogleService-Info.plist` in `ios/Runner/` (iOS).
3. For Android Gradle plugin integration (when enabling Crashlytics/Google Services), apply the Google Services and Crashlytics Gradle plugins in `android/settings.gradle.kts` and `android/app/build.gradle.kts` per the official FlutterFire documentation.
4. Once `firebase_options.dart` is generated, pass `options: DefaultFirebaseOptions.currentPlatform` to `Firebase.initializeApp(...)` inside `lib/core/firebase/firebase_bootstrap.dart` (keep `firebase_options.dart` out of public repos if desired, or follow your team's Firebase key policy).

## Deploying the `aiAssistant` Cloud Function (Claude API + Firebase Secrets)

The Flutter app never calls Claude directly; requests go through the `aiAssistant` callable Cloud Function in `functions/index.js`.

1. **Install Firebase CLI and log in**:
   ```bash
   npm install -g firebase-tools
   firebase login
   firebase use <your-firebase-project-id>
   ```
2. **Install Cloud Function dependencies**:
   ```bash
   cd functions
   npm install
   cd ..
   ```
3. **Store your Anthropic Claude API key in Firebase Secrets** (never hardcode it in code):
   ```bash
   firebase functions:secrets:set ANTHROPIC_API_KEY
   ```
   Paste your `sk-ant-...` key when prompted.
4. **Deploy the function**:
   ```bash
   firebase deploy --only functions
   ```
   *(Ensure your Firebase project is on the Blaze pay-as-you-go plan, which is required for Firebase Secrets and outbound API calls from Cloud Functions.)*

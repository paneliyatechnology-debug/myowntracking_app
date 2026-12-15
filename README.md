# SmartMeet — Client Meeting, Visit & Follow-up Manager

A cross-platform (Android, iOS, Web) Flutter application built with Riverpod, GoRouter, Material 3, Firebase, and timezone-aware local notifications.

## Architecture

```
lib/
  core/
    constants/      # Collection keys, notification channels, timezones
    theme/          # Light/Dark Material 3 themes, palette, Inter typography
    router/         # GoRouter routes & auth redirect guard
    services/       # FirebaseBootstrap, LocalStorage, NotificationService, ReminderEngine, ExportService, CommunicationService
    utils/          # Date/time helpers, validators, platform file downloads
    widgets/        # Responsive AppShell, MeetingCard, SummaryCard, StatusBadge, QuickCreateSheet
  data/
    models/         # UserProfile, Client, Meeting, ReminderConfig, Followup, AppNotification, ActivityLog, AppSettings
    repositories/   # Auth & Data repositories (Local Persistent + Cloud Firestore/Firebase Storage)
    providers/      # Riverpod 3 providers & SmartMeetController
  features/
    authentication/
    dashboard/
    meetings/       # Create/Edit form, Detail & Status Timeline, History with pagination & filters
    clients/        # Directory, duplicate mobile matching, Client Detail & interaction history
    calendar/       # Month, Week, Day views with indicator dots
    followups/      # Today, Upcoming, Overdue, Completed follow-ups
    notifications/  # Notification Center with unread counts & deep linking
    reports/        # KPIs, fl_chart Weekly/Monthly charts, PDF & Excel (.xlsx) export
    settings/       # Theme, date/time format, timezone, permissions, JSON Backup/Restore, CSV Export/Import
    profile/        # User profile & logout
    more/           # Mobile More hub
```

## Running Immediately (Local Persistent Mode)

Local Workspace stores its data on the device using `SharedPreferences`. New workspaces start without sample clients or meetings. Local Workspace is separate from Firebase and does not authenticate users against Firebase.

```bash
flutter pub get
flutter run
```

## Firebase, Google Sign-In, Resend Email & Push Configuration

SmartMeet runs locally out of the box when Firebase is not configured. To activate Cloud Sync, Google Sign-In, FCM push notifications, and Resend email calendar invitations:

### 1. Firebase & Android Setup
1. Install Firebase & FlutterFire CLIs:
   ```bash
   npm install -g firebase-tools
   dart pub global activate flutterfire_cli
   ```
2. Log in and link your Firebase project:
   ```bash
   firebase login
   flutterfire configure --android-package-name=com.jaydeep.myownfollow.my_own_follow
   ```
   Ensure `android/app/google-services.json` is placed under `android/app/` (the Gradle build automatically applies `com.google.gms.google-services` when present) and `lib/firebase_options.dart` is updated.
3. Enable **Authentication** (**Email/Password** and **Google** providers), **Cloud Firestore**, **Firebase Storage**, and **Cloud Messaging** in Firebase Console.
4. Add your Android **SHA-1** and **SHA-256** fingerprints in Firebase Project Settings -> Android App (`com.jaydeep.myownfollow.my_own_follow`) for Google Sign-In. Use the fingerprints for the keystore that signs the APK users install (the current Gradle `release` build is explicitly debug-signed, so its debug fingerprints are not suitable for a Play production release).
5. In Google Cloud Console -> APIs & Services -> Credentials, create/select the OAuth 2.0 **Web application** client in Firebase project `smartmeet-client-manager`. Re-download `google-services.json`; it must contain both the Android OAuth client and a `client_type: 3` Web OAuth client. The checked-in file currently contains no OAuth clients, so Google login cannot work yet.
6. Pass that Web OAuth client ID to every production build, for example:

   ```bash
   flutter build apk --release --dart-define=GOOGLE_WEB_CLIENT_ID=YOUR_WEB_CLIENT_ID.apps.googleusercontent.com
   ```

   `google_sign_in: 7.2.0` is used by this app. Its v7 API requires the value as `GoogleSignIn.instance.initialize(serverClientId: ...)`; the app deliberately refuses Google login when the build value is absent rather than issuing a token for the wrong audience.
7. Enable Email/Password and Google in Firebase Authentication -> Sign-in method. If Email/Password reports `admin-restricted-operation`, Identity Platform/Firebase Authentication policy is blocking end-user account creation. Do not work around that in the app: either allow self-service registration for this tenant, or invite users and have an administrator provision accounts through the approved identity workflow.

### 2. Resend Email Provider Setup (Calendar Invitations)
1. Verify your sending domain in Resend and copy your API key and webhook signing secret.
2. Copy `.env.example` to `functions/.env` for non-secret configuration (`RESEND_FROM_EMAIL` — never put secret API keys inside `.env`):
   ```bash
   cp functions/.env.example functions/.env
   # Set RESEND_FROM_EMAIL=meetings@yourdomain.com inside functions/.env
   ```
3. Store Resend secrets securely in Firebase Secret Manager:
   ```bash
   firebase functions:secrets:set RESEND_API_KEY
   firebase functions:secrets:set RESEND_WEBHOOK_SECRET
   ```
4. (Optional) Store WhatsApp Cloud API secrets if enabling WhatsApp reminders:
   ```bash
   firebase functions:secrets:set WHATSAPP_ACCESS_TOKEN
   firebase functions:secrets:set WHATSAPP_PHONE_NUMBER_ID
   ```

### 3. Deploy Rules, Indexes & Cloud Functions
```bash
cd functions
npm install
npm test
npm run build
cd ..
firebase deploy --only firestore:rules,firestore:indexes,storage,functions
```
5. In the **Resend Dashboard -> Webhooks**, add the deployed `processCalendarResponses` HTTPS URL, subscribe to `email.delivered`, `email.bounced`, `email.delivery_delayed`, and `email.failed`, and set the signing secret via `RESEND_WEBHOOK_SECRET`.

> **Note:** Until live Firebase credentials and Resend secrets are configured and deployed, **Send Invitation** reports unconfigured status instead of faking delivery, while **Download .ics** always works offline.

## Building & Deployment

### Android
```bash
flutter build apk --release
# or App Bundle for Play Store:
flutter build appbundle --release
```

### iOS (macOS + Xcode required)
```bash
cd ios && pod install && cd ..
flutter build ios --release
```
Ensure Push Notifications and Background Modes (`Remote notifications`, `Background fetch`) are enabled in Xcode Signing & Capabilities.

### Web
```bash
flutter build web --release
firebase deploy --only hosting
```

## Testing & Quality Checks
```bash
flutter analyze
flutter test
```
# REST API configuration

Set the backend URL at build or run time using Flutter's environment define:

```sh
flutter run --dart-define=API_BASE_URL=http://localhost:3000/api/v1
```

Use a reachable backend address for the target device (localhost refers to the device itself). Restart or rebuild the app after changing the value. If omitted, the app uses its platform default.


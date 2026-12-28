# Firebase setup

Use an isolated Firebase project you control. Follow the [README instructions](README.md#firebase-configuration). Android uses com.sepsisguard.sepsisguard_mobile and Apple uses com.sepsisguard.sepsisguardMobile. Keep the generated files locally.

Create a default Firestore database in Native mode with restrictive rules. Auth can create an account even when rules block profile creation. After reviewed rules deployment, verify the existing email and sign back in to complete any missing profile using the same UID.

1. In Authentication review email verification and reset templates, authorized link domains, password policy and support address. The Flutter app sends the hosted action links. See [Firebase user management](https://firebase.google.com/docs/auth/flutter/manage-users).
2. Run the [local tests](TESTING.md). Review the [schema](FIRESTORE_SCHEMA.md), [security and separate deployment procedure](FIRESTORE_SECURITY.md), retention, backups, data processing, operator IAM and costs. Keep real patient data out of tests.
3. In App Check register Android Play Integrity with the release certificate SHA-256, and App Attest with DeviceCheck fallback for Apple. Debug builds use debug providers. Register only approved development devices privately, keep debug tokens out of source and logs, and revoke them when retired. Review metrics on signed devices before separately authorizing enforcement. No enforcement change was made. See [App Check providers](https://firebase.google.com/docs/app-check/flutter/default-providers).
4. After approval and activation follow [nurse approval](NURSE_APPROVAL.md) and [patient assignment](PATIENT_ASSIGNMENT.md). Direct Flutter transactions use Firebase Auth and Firestore rules. The mobile path needs no callable backend. Remote notification dispatch is a separate [Functions deployment](NOTIFICATIONS_SETUP.md).
5. On Windows from the repository root run the following. For Apple use [iOS setup](IOS_SETUP.md).

```powershell
flutter pub get
flutter build apk --debug
```

Optional sampling overrides use `flutter build apk --debug --dart-define=LIVE_SECONDS=10 --dart-define=HISTORY_SECONDS=60`. Use positive seconds and keep the historical interval consistent across clients. Each accepted reading stays local. Cloud use incurs reads, writes and storage. Monitor quotas and costs before rollout.

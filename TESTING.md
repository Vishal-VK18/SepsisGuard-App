# Verification

Run from the Flutter project root on a machine with the required SDKs.

```powershell
flutter doctor -v
flutter pub get
dart format lib test integration_test tool
flutter analyze --no-pub
flutter test --no-pub -j 1 -r expanded
flutter test --no-pub -j 1 --dart-define=CAPTURE=true
flutter test --no-pub tool/icons.dart
# Only on a disposable test installation. This can replace existing app data.
flutter test integration_test/app_test.dart -d DEVICE_ID --no-pub
flutter build apk --debug --no-pub
```

The last command restores the application entry point after an integration run. A successful Android build produces build/app/outputs/flutter-apk/app-debug.apk. The CAPTURE flag regenerates 390dp preview files in docs using fictional identities and the actual font. The icons tool rasterizes the original SVG directly at the platform asset sizes.

## Automated coverage

- test/core_test.dart covers form validation, role routing, BLE fragmentation, rejection, missing and stale values, sequence gaps, disconnection, bounded backoff, private network checks, migration from SQLite v1, duplicate suppression, cross-account encryption, offline queues, failed upload recovery, cleanup, CSV and PDF.
- test/widget_test.dart checks startup, persisted onboarding, unavailable sign-in, notification routing and revocation, keyboard insets, reduced motion and 1.4× text, plus role-specific navigation at 360, 390, 412 and 430dp. The injected test repository lives in test only.
- test/receiver_test.dart checks the receiver handshake, encrypted file and replay receipts on isolated loopback. It does not prove LAN reachability or certificate trust on a phone.
- integration_test/app_test.dart uses isolated shared preferences and unavailable Firebase. It exercises first launch through form rejection on the target device. The Android test APK compiled. Both installation attempts were blocked by INSTALL_FAILED_USER_RESTRICTED. No physical UI assertions ran. A separate host widget test covers this path.
- firebase/functions/access.test.js tests rules and runs handlers against local Firestore using fictional contexts. It covers role and ownership isolation, denied writes, revoked assignments, concurrent acknowledgement, separate resolution, stale events, duplicate retry, per-installation token changes and sample ordering. Handler tests call .run directly, so they do not test production authentication, App Check attestation, trigger delivery or FCM.

## Local backend

Use Java 25 for the Firebase CLI, Node 22 and npm. Run these commands inside firebase/functions.

```powershell
$project = Read-Host "Your Firebase project ID"
npm.cmd ci
npm.cmd run build
.\node_modules\.bin\firebase.cmd emulators:exec --config ../../firebase.json --project $project --only "firestore,auth,functions" "node --test access.test.js"
```

Tests require both loopback addresses and clear the local emulator database. Use a fresh instance. Auth verification and password reset links are consumed from the emulator only. A second SDK client restores and refreshes the session. This does not prove native persistence across process death. Direct mobile-shaped writes run under rules. The Functions emulator initializes the trigger and invokes it on local creates. Its handler explicitly suppresses FCM network calls in emulators. Backend dispatch logic is separately exercised with an injected message capture and emulator documents. Expected permission-denied log lines are produced by negative tests. Never point this test suite at a deployed database.

## Physical acceptance still required

1. Approve USB installation on the test device or use an authorized emulator. Verify launch, keyboard, text scaling, small safe areas, app switching, rotation and relaunch. Capture frame timings and memory in profile mode.
2. Use separate fictional accounts against local emulators. Never seed the live project. Verify email flow, approval pending, assignment, sharing revoked while viewing a report, notification tap after logout, multi-device acknowledgement and interrupted sync. Verify that deleting an account or revoking access ends the corresponding private session.
3. Test an enrolled watch with missing sensors, disabled Bluetooth, denied permissions, poor reception, packet loss, dropped bonds, reconnect, stale capture time, low storage and simultaneous warning signals. Compare each received value with actual instrument output. Confirm independent warning behavior on the full firmware before any field use.
4. Disconnect internet with BLE running, restart, restore connectivity and compare record IDs, warning age, duplicate count, sampling, clinical data gaps and receipt times. Repeat with a local desktop, revoked sharing, bad certificate, wrong code and dropped ACK.
5. Verify foreground service indicators, notification privacy, background restrictions, battery saver, forced termination and recovery. Check PDF and CSV content and temporary file cleanup on both platforms. Complete IOS_SETUP.md on macOS.

## Recorded results

19 Flutter tests and 11 Firebase tests passed. Static analysis was clean and TypeScript compiled. The updated debug APK installed in place on the Redmi. Android reported a successful cold launch and the process remained alive on a follow-up check. The full physical integration suite was not run against the existing installation. No account was created on the live project.

See [development status](DEVELOPMENT_STATUS.md) for the latest results. Physical BLE, signed iOS, trusted LAN pairing and live Firebase workflows remain unverified.

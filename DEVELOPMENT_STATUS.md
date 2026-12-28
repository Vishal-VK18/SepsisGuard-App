# SepsisGuard development status

## Firebase integration checkpoint

The project uses contributor-generated Android and iOS registrations. Deployment and billing are outside the repository setup.

Local tests cover the Firebase client contract. A new deployment requires Email/Password sign-in, reviewed Firestore rules and indexes, operator provisioning and separate push setup.

| Area | Implementation and evidence |
| --- | --- |
| Startup and login | Generated options, project checks, App Check providers, retry, native Auth listener and UID-keyed navigation. Android app launched. SDK sign-in, verification, password reset, sign-out and restored token tested locally. Native session persistence still needs an authorized sign-in and restart. |
| Patient and nurse registration | Linked profile batches, verification gate, interrupted registration recovery, pending and rejected states. Auth emulator and Firestore rules tested using SDK clients. |
| Authorization | Trusted operator CLI and shared Admin SDK module. Tested approval, rejection, revocation, tenant mismatch, assignment, removal, consent epochs and unauthorized access locally. |
| Firestore | Candidate rules and indexes in firebase/. Direct client transactions for profiles, latest data, history, alerts, notes, tokens and deletion requests. Rules tested locally. Production indexes and rules require review and deployment. |
| SQLite and BLE | Per-user encrypted payloads, warning priority, retry, history and stale handling. Host tests cover queue failures and recovery. Actual watch and network interruption tests remain. |
| Patient and nurse screens | Existing artwork and components preserved. Empty roster data no longer causes a timestamp cast failure. Alert lookup uses patient-scoped IDs or a unique authorized route. Widget and logic tests passed. |
| Alerts and FCM | Separate acknowledgement and resolution with immutable events. TypeScript dispatch and privacy checks exercised with captured messages. Emulator trigger discovery and invocation verified with live sending disabled. No FCM or APNs delivery assertion. |
| Account deletion | Recent sign-in and request submission tested under rules. An authorized operator must handle review, retention and erasure. |

See [setup](FIREBASE_SETUP.md), [schema](FIRESTORE_SCHEMA.md), [rules](FIRESTORE_SECURITY.md), [nurse administration](NURSE_APPROVAL.md), [assignment](PATIENT_ASSIGNMENT.md), [notifications](NOTIFICATIONS_SETUP.md) and [testing](TESTING.md).

## Implemented

1. Checked the existing Flutter Android and iOS starter, both application identifiers, toolchains, local design and serial sources. All 249 expected exports were found plus two inventory files. All 88 screen references reviewed in the local design reference. SCREEN_MAPPING.md records shared states and role adaptations.
2. Added Plus Jakarta Sans with OFL, design tokens, original path-based characters, icons, scenes, logos, scallops, reusable panels, transitions and reduced-motion support. No reference screen PNG is packaged.
3. Launch, three onboarding pages, role selection, validation, Firebase registration, verification, login, password reset, profile, privacy, biometric lock and deletion requests.
4. Patient dashboard, details, watch, history, alerts, permissions, desktop and synchronization.
5. Nurse dashboard, authorized roster search, filters, live readings, notes, alerts, acknowledgement and resolution.
6. Per-UID encrypted SQLite payloads, migration v3, sampling and warning flags, duplicate handling, timestamp indexes, pending queues, retry accounting, protected cleanup.
7. Firestore rules, server-controlled roles, care sharing, assignment administration, authenticated Firestore ingestion, transactional staff actions and audit.
8. Authenticated GATT proposal and companion TMP117 firmware from the available OLED sketch. Original directories untouched.
9. Local alerts, notification rotation, private FCM routing, server-side dispatch and Android foreground service.
10. Desktop QR and manual pairing, private IPv4 WSS, HMAC proof, persistent queue, heartbeats and matching receipts.
11. PDF preview, trends, gaps, received warning history, CSV and confirmed sharing.
12. Inspected 390dp widget previews. Fixed narrow onboarding overflow, restored Figma icon assets and adjusted composition. Added scan and delivery activity painters.
13. Verification complete for locally available checks. Android debug build succeeded after installing build dependencies and limiting Gradle memory and workers. Source formatting, dependency resolution and Flutter analysis completed. The application entry point was rebuilt after the integration-test attempt.

## Verified results

| Check | Outcome |
| --- | --- |
| Flutter SDK and Android tools | Flutter 3.50.4, Dart 3.14.4, JDK 24, compile SDK 37, target 36 |
| flutter analyze --no-pub | No issues found |
| Flutter host tests | 19 passed, 0 failed across data, receiver and widget tests |
| Firebase emulator | 11 passed, 0 failed on Java 25 and Node 22. Local Auth, Firestore and Functions emulators only |
| Native launcher assets | 1 compilation test passed. Original SVG rendered at both platform densities |
| Android debug application | build/app/outputs/flutter-apk/app-debug.apk |
| APK audit | com.sepsisguard.sepsisguard_mobile, SepsisGuard 1.0.0, arm64-v8a, armeabi-v7a, x86_64, 52 packaged SVGs and zero reference screenshots |
| Android phone | Redmi 2312DRAABI accepted the updated application via adb install -r. Cold launch reported Status ok in 9832 ms. Process and app UI present on follow-up. No live credentials used. Earlier integration-test APK installation was restricted |
| iOS | Bundle ID preserved. Info.plist, APNs and keychain entitlements, notification delegate, icons and Bluetooth modes prepared. XML parsed. macOS verification pending |

The APK is a local build artifact. Each developer generates a new one from source.

## Remaining work and operating limits

The latest pass covers manual history paging and separate sample batches, alert updates cached for returning patients, guarded deep links, persistent upload failures, new warning priority, replay protection, connection activity animation and account-specific device registration. These features have varying test coverage. See TESTING.md for exact assertions. Reports use up to 2,000 measurements per selected batch and the loaded alert window. Nurse views depend on online assignments and the recent alert subscription is capped at 200 events per patient. The local history window can be paged. The connection receiver is for development only. Loopback tests did not use production TLS. Local storage metadata is visible while payloads are encrypted. Approval and account deletion require trusted operators. No automatic cloud pruning or production release signing is configured.

Additional polish still includes fully articulated character expressions, shared-element transitions, complete per-frame visual comparisons, live-device motion profiling and native state restoration. Technical states and confirmation dialogs share adaptive screens. The original staff-only patient assignment and simulated flows are intentionally excluded from direct mobile access.

## External dependencies and limitations

Client configuration is generated locally. No cloud deployment. End-to-end authentication, push delivery, real hospital assignments and App Check remain unverified. No wearable pairing or hardware test. Supplied sketch only reads TMP117. Full MAX30102, MPU6050 and local warning firmware still required. Desktop requires a trusted local endpoint. No macOS build, signing, APNs, process restoration or device power profiling. No guarantee of background monitoring. The UI adapts staff-only and unsupported reference states. Pixel-perfect matching across all devices has not been established. See the protocol and setup documents.

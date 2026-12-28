<div align="center">
  <img src="assets/logo/Symbol.svg" width="106" alt="SepsisGuard watch logo">
  <h1>SepsisGuard</h1>
  <strong>IoT-Based Patient Monitoring and Early Warning System</strong>
  <p><em>Stay connected. Monitor with care.</em></p>

![Flutter](https://img.shields.io/badge/Flutter-02569B?logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-0175C2?logo=dart&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-F7C948?logo=firebase&logoColor=292F36)
![SQLite](https://img.shields.io/badge/SQLite-07405E?logo=sqlite&logoColor=white)
![BLE](https://img.shields.io/badge/Bluetooth_LE-1759B3?logo=bluetooth&logoColor=white)
</div>

## Project overview

SepsisGuard is an academic engineering project exploring affordable wearable monitoring for rural hospitals and other resource-constrained settings. A patient uses a phone to collect readings from a wearable. A nurse uses the same Flutter app to follow assigned patients, review warnings and record actions.

**Development snapshot** · The Android debug app has launched on a Redmi Note 13. Flutter and local Firebase tests cover the main data and access paths. Complete wearable integration, remote push delivery and iOS operation still need device testing.

> [!WARNING]
> This research prototype has no established clinical validation. Never use it as the sole means of emergency monitoring. See the [medical disclaimer](#medical-disclaimer).

### Contents

[Problem](#problem-statement) · [Architecture](#system-architecture) · [Features](#key-features) · [Roles](#patient-and-nurse-roles) · [Hardware](#hardware-components) · [Stack](#technology-stack) · [Screenshots](#application-screenshots) · [Structure](#project-structure)<br>
[Setup](#getting-started) · [Firebase](#firebase-configuration) · [Run](#running-the-application) · [Tests](#testing) · [Build](#building-the-application)<br>
[Data](#database-architecture) · [BLE](#bluetooth-communication) · [Security](#security-and-privacy) · [Status](#development-status) · [Roadmap](#future-roadmap) · [Author](#author) · [License](#license)

## Problem statement

A poor internet connection can interrupt remote observation even when a watch is still sending readings to a nearby phone. SepsisGuard keeps collection and local history on the patient's device. When connectivity returns, it uploads queued readings and distinguishes delayed measurements from current transmissions. A nurse can see when a patient has stopped transmitting instead of seeing an old value presented as live.

## System architecture

```mermaid
flowchart LR
    W["ESP32-C3 wearable<br/>Hardware verification pending"] -->|BLE| P["Flutter · Patient"]
    P -->|Validated readings| S[("SQLite on phone")]
    S -->|Patient sync queue| F[("Cloud Firestore")]
    A["Firebase Authentication"] --> P
    A --> N["Flutter · Nurse"]
    O["Trusted operator"] -->|Approvals and assignments| F
    F -->|Authorized snapshots| N
    N -->|Notes and alert actions| F
    F -.->|New warning| C["Cloud Functions<br/>Local tests only"]
    C -.-> M["FCM · delivery unverified"]
    M -.-> N
    F -.-> D["Hospital dashboard · planned"]
```

Both roles share a single codebase. The patient phone is the BLE gateway. Remote monitoring requires connectivity, an approved staff account, an active assignment and patient consent.

## Key features

### Patient

Pair a watch, inspect sensor availability, view history, review warnings and export a report. The privacy screen lists assigned nurses and lets the patient withdraw sharing. The synchronization screen shows pending work and the last confirmed receipt.

### Nurse

Search the assigned roster, filter by ward or connection status, inspect recent readings and open alerts. Add notes and review the measurement that triggered an event. Stale or revoked assignments cannot authorize a new medical record read under the supplied rules.

### Shared features

Email verification, password recovery, profile editing, optional biometric unlock, notification preferences and account deletion requests. The interface uses original SVG illustrations, the Guardy mascot and reduced-motion support.

### Offline functionality

SQLite retains accepted readings locally. A persistent queue prioritizes warnings, retries failed uploads with backoff and records confirmed writes. Nurse views require current server authorization. Local storage cannot deliver a remote alert while the phone is offline.

### Wearable connectivity

The patient app scans for the configured BLE service, reads the watch identity and subscribes to packet notifications. It handles fragmented packets, sequence gaps, duplicate packets and reconnect attempts. Unavailable measurements appear as an em dash.

### Alert management

Device warnings and connection events have distinct sources. A nurse can move an alert from **Active → Acknowledged → Resolved**. Each transition records an actor and time. Acknowledgement alone leaves the alert open. Delayed events can enter history without triggering a fresh emergency message.

## Patient and nurse roles

| Capability | Patient | Nurse |
| --- | --- | --- |
| Authentication | Verified email and patient profile | Verified work email and staff approval |
| Watch pairing | Pair a personal device | Guide the patient |
| Live monitoring | Own BLE stream | Authorized cloud snapshots |
| Assigned patient monitoring | Manage consent and see care team | View assigned roster only |
| Health history | Own local readings | Assigned patients' shared history |
| Emergency notifications | Local warnings when enabled | Authorized push when configured |
| Alert acknowledgement | Review status | Acknowledge and resolve separately |
| Device management | Connect, retry and forget | Inspect shared device status |
| Reports | Export personal data | Export authorized records |
| Profile management | Edit personal details | Edit personal details, with privileges controlled by an operator |

## Hardware components

| Component | Intended function | Evidence in this repository |
| --- | --- | --- |
| Seeed Studio XIAO ESP32-C3 | Wearable controller and BLE peripheral | Companion sketch and GATT adapter |
| MAX30102 | Optical pulse and oxygen sensing | Packet fields supported, sensor firmware pending |
| TMP117 | Temperature sensing | Companion sketch includes temperature acquisition |
| MPU6050 | Motion and orientation sensing | Packet fields supported, full firmware pending |
| SSD1306 OLED | On-watch display | Temperature display in the sketch |
| Buzzer | Local audible warning | App accepts reported state, alarm firmware pending |

The [companion sketch](firmware/SepsisGuard/) covers a subset of the design. No physical sensor or end-to-end watch result is claimed.

## Technology stack

| Layer | Implementation |
| --- | --- |
| Mobile framework and language | Flutter and Dart |
| State management | Stateful widgets, `setState`, `StreamBuilder` and account-scoped `Monitor` subscriptions |
| Navigation | Material app, role-specific tabs and an in-app screen stack |
| Authentication and attestation | `firebase_core`, `firebase_auth`, `firebase_app_check`, `local_auth` |
| Cloud database | `cloud_firestore` snapshots, batched writes and transactions |
| Local storage | `sqflite`, `cryptography`, `flutter_secure_storage` and `shared_preferences` |
| Bluetooth | `flutter_reactive_ble` and `permission_handler` |
| Notifications | `firebase_messaging` and `flutter_local_notifications` |
| Charts and graphics | Flutter custom painting, `flutter_svg` and Plus Jakarta Sans |
| Reports | `pdf`, `printing` and `share_plus` |
| Backend services | Node.js 22, TypeScript dispatch, JavaScript administration, Firebase Admin SDK and Cloud Functions |

## Application screenshots

Flutter widget-test renders at 390 logical pixels wide. The role selector shows a pre-configuration state. Names and assignments are fictional test fixtures. These previews contain no real medical records.

<table>
  <tr><th>Onboarding</th><th>Role selection</th></tr>
  <tr>
    <td><img src="docs/screenshots/Intro.png" width="275" alt="Onboarding illustration of a nurse helping a patient fit the watch"></td>
    <td><img src="docs/screenshots/Access.png" width="275" alt="Patient and nurse role selection"></td>
  </tr>
  <tr><th>Patient dashboard</th><th>Nurse dashboard</th></tr>
  <tr>
    <td><img src="docs/screenshots/patient.png" width="275" alt="Patient waiting for a watch, with unavailable measurements"></td>
    <td><img src="docs/screenshots/nurse.png" width="275" alt="Nurse roster with a fictional patient and no fresh data"></td>
  </tr>
</table>

## Project structure

```text
android/  ios/          Native platform projects and signing settings
assets/                 Guardy, scenes, icons, logo and fonts
docs/                   Selected screenshots and dependency inventory
firebase/
  firestore.rules       Access control and input validation
  firestore.indexes.json
  functions/            Administration, triggers and emulator tests
firmware/SepsisGuard/   Companion ESP32-C3 sketch
lib/
  main.dart             Startup, onboarding and authenticated entry
  design.dart           Shared components and theme
  data/                 Packet validation, SQLite, sync and Firestore
  features/             Role views, account settings and reports
  services/             BLE, notifications and paired LAN transport
test/                   Flutter, SQLite and loopback tests
integration_test/       Device startup and form checks
tool/                   Icon generation and development receiver
```

## Getting started

Use Flutter stable with Dart 3.14.4 or a compatible newer 3.x SDK. The lockfile requires Flutter 3.47.0 or later. The recorded Windows setup used Flutter 3.50.4, JDK 24, Android SDK 37, NDK 28.2.13676358 and CMake 3.22.1. Android requires API 26 or later. The local emulator suite was tested with Java 25 and Node.js 22.

Use a physical BLE-capable Android device and compatible wearable for pairing tests. iOS development requires macOS, Xcode and an Apple signing team for device testing.

```sh
git clone https://github.com/Vishal-VK18/SepsisGuard-App.git
cd SepsisGuard-App
flutter doctor -v
flutter pub get
```

## Firebase configuration

Use a development project you control. Generate the client configuration **before** analysis, tests or running the app. The following shell commands use an example project variable. Replace its value with your own project ID.

```sh
npm install -g firebase-tools
firebase login
dart pub global activate flutterfire_cli
PROJECT_ID="your-firebase-project-id"
flutterfire configure --project="$PROJECT_ID" --platforms=android,ios
```

1. Register Android `com.sepsisguard.sepsisguard_mobile` and iOS `com.sepsisguard.sepsisguardMobile` in the same project. Verify `lib/firebase_options.dart`, `android/app/google-services.json` and `ios/Runner/GoogleService-Info.plist` exist. Download a missing native file from your own project settings. Runner already references its plist.
2. Enable Email/Password sign-in, configure verification and password reset emails, and create a default Firestore database in Native mode. Review the [security rules and indexes](FIRESTORE_SECURITY.md) before deploying them to your own environment. A deny-all policy will prevent profile creation even after email verification.
3. Configure [App Check](FIREBASE_SETUP.md) for development and signed builds. Keep debug tokens private. Follow [notification setup](NOTIFICATIONS_SETUP.md) for FCM, APNs, the dispatch trigger and cost considerations. The trigger is configured for `asia-south1`. Review region compatibility with your database.
4. Register a nurse, verify the email and follow the [operator approval guide](NURSE_APPROVAL.md). The patient enables sharing before an authorized operator [assigns the patient](PATIENT_ASSIGNMENT.md). The operator CLI checks its explicit target against the local Android configuration.

The generated files are ignored for portability. FlutterFire may add local app mappings to `firebase.json`. Keep those mappings out of commits while retaining the shared rules, emulator and Functions configuration. No credentials or live project are supplied.

## Running the application

```sh
flutter devices
flutter run
```

Select a device when prompted. A patient can use **My Watch** to start pairing. The nurse view starts with an empty roster until an assignment is authorized.

## Testing

```sh
flutter analyze
flutter test
```

For a disposable test device, run `flutter test integration_test/app_test.dart -d DEVICE_ID`. This may replace the installed app. It exercises the startup and form validation paths.

To test the backend, start from the repository root with the project variable set as above. Use a fresh local emulator instance. Tests clear local Firestore fixtures and require loopback Auth and Firestore endpoints.

```sh
cd firebase/functions
npm ci
npm run build
npx firebase emulators:exec --config ../../firebase.json --project "$PROJECT_ID" --only firestore,auth,functions "node --test access.test.js"
cd ../..
```

See [testing notes](TESTING.md) for PowerShell commands, coverage and hardware acceptance checks. The emulator suppresses external push delivery.

## Building the application

```sh
flutter build apk --debug
flutter build apk --release
```

The debug APK is written to `build/app/outputs/flutter-apk/app-debug.apk`. The current release configuration uses debug signing for development. Configure a private release keystore and appropriate signing configuration before distribution. Never commit signing files or passwords.

On macOS, use `flutter build ios --debug --no-codesign` for a compilation check. Review the [iOS setup](IOS_SETUP.md), capabilities, signing, APNs and App Attest configuration in Xcode before building a signed archive with `flutter build ipa`.

## Database architecture

- **SQLite** stores per-user records with encrypted payloads and independent cloud and desktop delivery flags. The phone saves every accepted measurement. Warning transitions get queue priority.
- **Cloud Firestore** keeps one latest sample on `patients/{pid}`, with readings, sessions, devices, notes and alerts in subcollections. Default sampling targets ten seconds for live updates and one representative reading per minute for history. Warnings bypass the usual interval.
- **Authorization** uses `users/{uid}`, `nurseRequests/{uid}` and `users/{nurse}/assigned/{pid}`. An assignment includes a hospital and consent epoch. Withdrawing sharing invalidates old grants.
- **Recovery** compares timestamps in transactions so delayed uploads cannot replace newer live readings. Stable record IDs support retries. The phone marks delivery after acknowledgement.

See the [Firestore schema](FIRESTORE_SCHEMA.md) for paths, field meanings and timestamps.

## Bluetooth communication

The [watch service](lib/services/watch.dart) filters for `c3ea0100-57a4-4a81-8959-889ce360c001`, reads an encrypted identity characteristic and subscribes to notifications. The [decoder](lib/data/packet.dart) assembles newline-delimited UTF-8 JSON up to 2,048 bytes per line. Version 1 carries `v`, a boot identifier and an increasing `seq`, plus available measurements or device state. Packet validity controls which values can be displayed.

These details describe the [proposed BLE contract](BLE_PROTOCOL.md). Verify bonding, the actual GATT implementation, sensor readings and reconnect behavior on the target watch.

## Security and privacy

Firebase Authentication supplies identity. Firestore rules enforce ownership, role, consent and active hospital assignment. Selecting the nurse role only submits a request. Administrative credentials belong on a trusted operator workstation.

Firestore disk persistence is disabled. SQLite uses AES-GCM for payloads with keys held in platform secure storage. Local record IDs, timestamps and queue flags remain visible in database metadata. Reports can leave the app after confirmation. Lock-screen notifications use generic text and an event handle. The app checks the current authorized feed before displaying details.

Use fictional data for testing. Account deletion initiates an operator-reviewed request. Retention, incident response, production signing, deployment permissions and clinical oversight require separate review.

## Development status

| Area | Evidence and remaining checks |
| --- | --- |
| Flutter UI | Widget tests across four widths, illustrated onboarding and role views |
| Android | Debug build and earlier physical Redmi launch verified |
| iOS | Runner configuration prepared, macOS build and device checks pending |
| Patient authentication | Local Auth verification, password recovery and profile tests |
| Nurse authentication | Pending, approval, denial and revocation tested locally |
| Firebase integration | Rules, transactions and Functions exercised with local emulators |
| SQLite | Migration, isolation, retry and duplicate handling tested |
| BLE communication | Client and companion sketch available, hardware pairing pending |
| Live readings | Packet validation and freshness tested, physical readings unverified |
| Notifications | Local handling and backend payload tests, real FCM and APNs delivery pending |
| Reports | PDF and CSV generation tested, device sharing checks pending |
| Desktop integration | [Paired LAN transport](DESKTOP_INTEGRATION.md) and loopback tests, hospital dashboard planned |

More detail is available in the [development log](DEVELOPMENT_STATUS.md) and [screen map](SCREEN_MAPPING.md).

## Future roadmap

- Validate the complete wearable sensor set, warning firmware and extended BLE sessions.
- Test offline queue recovery across device restarts and long connectivity gaps.
- Expand multi-patient monitoring and develop a hospital desktop dashboard.
- Explore analytics and clinically evaluated machine-learning research with appropriate approvals.
- Exercise a broader Android and iOS device matrix, including background and battery restrictions.

## Medical disclaimer

SepsisGuard is an academic engineering prototype for research and demonstration. It has not been established as a clinically validated diagnostic system. It cannot diagnose or rule out sepsis. Do not rely on it as the sole means of emergency monitoring or use it to replace professional assessment.

## Author

**[Vishal D](https://github.com/Vishal-VK18)**<br>
B.Tech Computer Science and Engineering<br>
Artificial Intelligence and Machine Learning

## License

No explicit open-source license has been granted for this project. Third-party components retain their respective terms. See the [dependency inventory](docs/dependencies.csv) and the bundled font license in [assets/fonts](assets/fonts/).

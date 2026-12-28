# Monitoring notifications

Android uses the high-importance monitor channel and a separate watch foreground-service channel. Apple uses the Runner push entitlement, notification delegate and remote-notification background mode. Enable notifications from the signed-in app and grant OS permission. FCM registration and rotation use the secure installation UUID and owner-only token path. Logout attempts token deletion, unregisters and clears local notifications. Offline cleanup can fail. Verify invalid-token cleanup and account switching on real devices.

The patient receives a local device warning when permitted. The durable queue prioritizes warnings. The TypeScript trigger watches newly created patient alerts in asia-south1. It rechecks active status, age, consent, assignment, hospital, role and token ownership. A transaction reserves one attempt per alert and token before sending. A crash after reservation or a transient send failure can lose a notification. There is no guaranteed retry or arrival time. The authenticated alert center remains the source of truth.

Only generic text and a random event handle are sent. The OS presents background messages. Foreground messages use a local notification. Taps open details only from currently authorized alerts. Verify foreground, background, terminated, locked and revoked states. See [Flutter message handling](https://firebase.google.com/docs/cloud-messaging/flutter/receive).

## External setup

1. Review the Firebase Cloud Messaging API, service identity permissions, Eventarc region, quotas and cost. Deploying Functions requires a billing-enabled Blaze project. No billing, API enablement or deployment was performed. See [Firebase Functions prerequisites](https://firebase.google.com/docs/functions/get-started).
2. For iOS configure the Apple team, push capability and signing profile in Xcode. Upload the APNs authentication key with Key ID and Team ID under Firebase Project settings, Cloud Messaging, Apple app configuration. Keep the key outside the project. Complete [iOS verification](IOS_SETUP.md).
3. Run local tests and review costs first. Only after separate explicit approval for billing, required services and deployment, use Node 22 and the following from PowerShell. Deploy just the dispatch trigger. The operator CLI stays local.

```powershell
$project = Read-Host "Your Firebase project ID"
Set-Location firebase/functions
npm.cmd ci
npm.cmd run build
Set-Location ..\..
firebase.cmd deploy --project $project --only functions:dispatch
```

4. On two authorized devices verify token rotation, stale-event suppression, a genuine wearable warning, notification privacy, opening details, acknowledgement, resolution and revocation. Emulator tests capture the message locally without contacting FCM. Do not rely on push as the sole emergency channel.

# Security review and deployment

The candidate is [firebase/firestore.rules](firebase/firestore.rules). Review the current Console rules, indexes and any changes made since inspection before deployment. Export a rollback copy first. No live rules or indexes were changed.

Registration binds the profile and companion record atomically to the signed-in UID and email. Unverified accounts can submit registration but cannot read private profiles or measurements. Only verified owners can update permitted profile fields and their own telemetry. Role, hospital membership, staff review and assignments require trusted administration. Sharing changes invalidate stale consent epochs. A verified nurse needs an active matching grant and hospital, the patient's consent and the current epoch for every medical read. Roster pointers carry IDs only. Alert changes require matching immutable events in the same commit. Notes are staff-only. Tokens are write-only to the owner and backend-readable. Other paths default to denial.

See [Firestore rule conditions and transaction limits](https://firebase.google.com/docs/firestore/security/rules-conditions). The Admin SDK bypasses client rules. Protect IAM, operator workstations and service accounts independently. Device telemetry is client-reported. Schema checks do not prove hardware provenance or clinical validity. Device clocks can drift. Test clock skew, quotas, billing, compromised accounts and device enrollment before use.

Run [TESTING.md](TESTING.md) and obtain explicit deployment approval. From the repository root use these separate commands **only after approval**. Wait for indexes to become ready. Stop if the CLI proposes deleting unrelated indexes.

```powershell
$project = Read-Host "Your Firebase project ID"
firebase.cmd deploy --project $project --only firestore:indexes
firebase.cmd deploy --project $project --only firestore:rules
```

Verify sign-in, registration recovery and denied cross-account access before allowing any use. Restore the reviewed rollback policy if authorization fails. No App Check enforcement change accompanies these commands.

## Account lifecycle

Deletion is a request. An authorized operator must verify the requester, review applicable retention obligations, revoke assignments and tokens, disable account access, handle subcollections, exports and backups, complete Auth deletion and record the outcome. Deleting a parent document alone leaves subcollections. There is no automated purge. Firestore offline persistence is disabled. Nurse records require server snapshots. Patient SQLite payloads and a patient profile cache remain on the device after logout for the same UID. Record IDs, timestamps and queue metadata remain visible to anyone with filesystem access. Protect the phone and review local retention before deployment.

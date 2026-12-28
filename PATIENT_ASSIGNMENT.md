# Patient assignment

Use the same authorized operator environment and variables as [nurse approval](NURSE_APPROVAL.md). The patient verifies their account, opens Privacy and chooses **Enable care team sharing**. Confirm the patient UID through a trusted identity check and verify the hospital independently. Patient ID equals Firebase Auth UID. The first assignment binds the patient to a hospital. Cross-hospital assignment is refused. Transfers require a separately reviewed migration.

```powershell
$project = Read-Host "Your Firebase project ID"
# Continue in firebase/functions after nurse approval
$patient = Read-Host 'Verified patient UID'
$bed = Read-Host 'Confirmed bed number'
node admin.js assign --project $project --operator $operator --nurse $nurse --patient $patient --hospitalId $hospital --ward $ward --bed $bed
```

Check the online nurse roster and patient care team. Confirm the correct ward and bed. A new patient has no readings until the wearable communicates. An ID on its own grants no read access.

To remove that assignment after an authorized decision run

```powershell
$project = Read-Host "Your Firebase project ID"
node admin.js remove --project $project --operator $operator --nurse $nurse --patient $patient
```

Removal deactivates the grant and updates the team. **Stop care team sharing** clears the patient team and increments the consent epoch. Older grants can retain ID-only assignment metadata. They cannot authorize medical access or dispatch, even after re-enabling consent. Remove old grants and issue fresh assignments after consent is restored. Server enforcement takes effect at commit. Check listener removal and report closure on each connected device. Existing exports and already delivered notifications cannot be recalled. Sharing consent is separate from syncing to the patient's personal cloud record.

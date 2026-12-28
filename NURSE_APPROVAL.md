# Trusted nurse administration

Register your development nurse through the existing Nurse form using a controlled work inbox. Verify the address and refresh. A pending request grants no access. Staff ID and hospital text are self-reported. Verify identity, employment, UID, hospital and ward independently before approval. Never approve by display name alone.

Use a trusted operator workstation with Node 22 and approved Application Default Credentials. Firebase CLI login alone does not grant the Admin SDK access. Use a dedicated IAM principal with only the necessary Auth user lookup and Firestore data permissions. Keep credentials outside the repository and app. The operator label is audit context supplied by the operator. Use IAM audit logging for independent attribution. The tool has project-wide authority.

Run in PowerShell after approval to manage an actual account. Use your own operator ID and reviewed values. If ADC is already provisioned skip the gcloud login.

```powershell
$project = Read-Host "Your Firebase project ID"
Set-Location firebase/functions
npm.cmd ci
gcloud auth application-default login --project $project
$operator = Read-Host 'Operator ID'
node admin.js list --project $project --operator $operator
$nurse = Read-Host 'Verified nurse UID from pending list'
$hospital = Read-Host 'Authorized hospital ID'
$ward = Read-Host 'Authorized ward'
node admin.js approve --project $project --operator $operator --nurse $nurse --hospitalId $hospital --ward $ward
```

Use one of the following only for the corresponding administrative decision. Reject applies to pending requests. Revoke applies to approved staff. It blocks the role first and cleans active grants in batches. Rerun revoke if cleanup is interrupted.

```powershell
$project = Read-Host "Your Firebase project ID"
node admin.js reject --project $project --operator $operator --nurse $nurse
node admin.js revoke --project $project --operator $operator --nurse $nurse
```

The script refuses emulator environments and checks the project against your local Android configuration. The test suite calls the shared administration module against loopback emulators. No live operator command was issued. Approval updates the nurse screen automatically when connected. Assignment is a separate action.

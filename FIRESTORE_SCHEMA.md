# Shared Firestore contract

The default database uses the same Auth UID for the profile, patient ID or nurse ID and request ID. All paths below are relative to the database. Trusted operator writes use the Admin SDK. Clients use server timestamps for creation, updates and actions. Device capture, phone receipt and session times are integer Unix milliseconds. The device clock is untrusted.

| Path | Data and ownership |
| --- | --- |
| users/{uid} | uid, email, name, requestedRole, role, hospital, sharing, epoch, team map of nurse UID to display name, consented, createdAt, updatedAt. Patient adds patientId, dob (YYYY-MM-DD), contact. Nurse adds staff. Trusted operator binds hospitalId and ward. Roles are patient, pending, nurse, rejected or revoked. |
| nurseRequests/{uid} | nurseUid, requestedHospital, staffId, requestedAt, status and trusted review information. |
| nurses/{uid} | Trusted staffId, nurseUid, approvalStatus, hospitalId on approval and review timestamps. Authorization uses users.role. |
| users/{nurse}/assigned/{pid} | patientId, nurseUid, hospitalId, epoch, active, assignedAt and revokedAt on removal. Single grant per pair. |
| patients/{pid} | ownerUid, patientId, name, createdAt, updatedAt, authorized hospitalId, ward, bed and team display names. latest holds one current sample or connection event. There is no second liveVitals copy. |
| patients/{pid}/devices/{device} | patient, device serial, optional firmware, connected, received, uploadedAt. |
| patients/{pid}/sessions/{session} | patient, session, device, connected, optional startedAt and endedAt, received, uploadedAt. |
| patients/{pid}/readings/{id} | A representative reading per time bucket (sample_ followed by the bucket number), or warning ID, with uploadedAt. |
| patients/{pid}/alerts/{id} | Sample, event, source (watch or gateway), severity, route UUID, uploadedAt and status. New actionable events start active. Older arrivals and session end can be historical. A nurse transitions active to acknowledged (ackBy, ackAt) then separately to resolved (resolvedBy, resolvedAt). |
| patients/{pid}/alerts/{id}/events/{action} | Immutable created, ack and resolve entries with actor, action and at. |
| patients/{pid}/alerts/{id}/delivery/{digest} | Backend-only attempt receipt per token with ownerUid, attempted and acceptance or failure metadata. |
| patients/{pid}/notes/{id} | Assigned staff text, actor, received and createdAt. |
| users/{uid}/tokens/{installation} | Private ownerUid, platform, token, updatedAt. Client writes or deletes its own installation. |
| audit/{id} | Trusted operator action, actor, target identifiers and time. |
| deletionRequests/{uid} | Recent authentication required. requestedAt queues a manual review. |

A sample carries id, patient, device, session, received, connected, sequence (seq for sensor packets), optional capture, sessionStarted, firmware and reported fields hr, spo2, temp, rr, position, angle, ax/ay/az, gx/gy/gz, red, ir, battery, voltage, lowBattery, signal, max, tmp, mpu, alert and buzzer. Missing fields are omitted. Technical events carry technical instead of fabricated readings. Monitoring status derives from connectivity and measurement age. Hospital IDs are protected fields supplied by a trusted operator, without a public hospital directory.

The mobile client uses transactions to compare received times before overwriting the latest sample, bucket, device or session. Warning IDs are deterministic for watch packets and persisted UUIDs for gateway events. SQLite marks delivery only after confirmation. The displayed receipt time is the local confirmation time. The older callable ingestion implementation also uses receipts and an installation index for its token endpoint. Neither is needed by this client.

Composite collection indexes cover assigned (hospitalId, active) and nurseRequests (status, requestedAt). Time-ordered alerts, notes and reading ranges use single-field indexes. Keep the same rules for a future desktop client. Never ship administrative credentials to a desktop dashboard.

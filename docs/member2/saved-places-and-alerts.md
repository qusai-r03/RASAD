# Saved places and citizen alerts

Independent backend changes based on e770a5b. No deployment, app wiring, or push delivery.

## Flutter contract

Send a Firebase ID token in the Authorization header using the Bearer scheme.
All eight operations are relative to the configured API base. The authenticated
active citizen determines the owner. Omit UID, radius, type and timestamps from writes.

| Request | Body or result |
| --- | --- |
| GET /me/saved-places | items array containing id plus the place fields |
| POST /me/saved-places | Place body below. Returns 201 and id. Three places per citizen, then 409. |
| PUT /me/saved-places/{id} | Full replacement. Unknown or other citizen's ID returns 404. |
| DELETE /me/saved-places/{id} | Returns id. |
| GET /me/notification-settings | nearbyAlerts and reportUpdates, both initially true |
| PUT /me/notification-settings | Both boolean flags. Returns saved settings. |
| GET /me/notifications | Newest first. items and next. Pass next as after, limit 1–100, default 30. |
| PATCH /me/notifications/{id}/read | Empty body. Idempotent. Returns id and isRead. |

Example place body

    {"name":"Home","address":"Amman","latitude":31.95,"longitude":35.91,"alertsEnabled":true}

Names are trimmed and limited to 60 characters, addresses to 120. Coordinates
must be finite and valid. The API rejects extra fields. Use the returned id
for edits. Each notification has id, type, reportId, title, message, createdAt
(UTC timestamp), state and isRead. Localize with type and state where needed.

- Ghazal can replace the pending repositories with authenticated calls and sync
  both preferences. Clear cached private data on sign-out or account switch.
- Mohammad can observe new alertProfiles/{uid}/notifications/{id} documents on
  the trusted side for FCM. Verify token ownership, active account and current
  preferences before sending. Use only type, reportId and notification ID in
  navigation data. Deduplicate on notification ID. Open nearbyReport on the
  shared map and reportStatus in the owner's detail screen after session restore.
- Qusai can integrate after review. The adapter uses match_approved_report
  when present and the existing nearby_reports on the integrated baseline.
  Keep the new collections inaccessible to direct Firebase clients. The default
  backend-only rules already deny unmatched paths.

## Storage and behavior

The server stores a bounded places map and settings in alertProfiles/{uid}.
A Firestore transaction serializes the place count check and write. A report
review, repair status change or explicit reopen enqueues a reportAlertJobs
document in the same transaction as the change and audit. Owner updates
cover approved, rejected, in_progress, resolved and reopened. Priority and
category edits do not enqueue alerts.

While FastAPI is running, a worker polls every 15 seconds for up to 25 jobs.
Only approvals trigger nearby matching, for active reports within 500 m of an
enabled saved place. Invalid official locations do not fall back to original
coordinates. Places added or edited after approval are excluded. The recipient's
preferences are checked at delivery. An owner inside the radius can receive
both event types. Each type has an independent preference.

The worker deletes a job after successful processing. An interrupted attempt
can retry. Deterministic private document IDs preserve read state and prevent
duplicate nearby alerts for the same report or duplicate owner alerts for the
same transition. Delivery is eventual. Sleeping servers defer work. The pilot
scans alert profiles on approval. Add geographic indexing and a monitored
worker with failed-job isolation before scaling.

## Verification

From the repository root with backend dependencies installed, run

    python -m unittest discover -s backend -p "test_*.py"

With a local Firestore emulator running, in a separate PowerShell session run

    $env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8080"
    python -m unittest backend.alerts.emulator_checks -v

Use the emulator's actual port. The checks require loopback, anonymous emulator
credentials and isolated demo projects. They stub token verification. Test real
Firebase login, UI, settings persistence, Android FCM and cold-start navigation
together after integration.

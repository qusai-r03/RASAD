# Notification integration contract (draft)

> Historical Member 4 handoff. The subsequent integration, API and device acceptance
> checklist are documented in [FCM integration](../member3/fcm-integration.md).

This document records the client behavior that exists in this branch and the
backend/UI decisions still needed. It is not an approved cross-team API
contract. No FID endpoint, preference store, or notification delivery API was
created in this work.

## FID lifecycle

`FcmService` exposes explicit registration/unregistration and the
`registeredFids` / `unregisteredFids` streams. Android auto-initialization is
disabled by default; the service requests notification permission and enables
registration only through an explicit call. The app does not yet connect these
events to authenticated login, logout, account switching, or account deletion.
It does not persist FIDs locally.

The backend already verifies Firebase ID tokens and resolves the trusted UID,
role, and active account in `backend/auth/session.py`. Firestore rules do not
allow clients to write citizen or employee profiles. Any future FID API must
derive UID from the verified token, never trust a UID in the request body, and
use backend-owned storage. It must support multiple installations per account
and specify idempotent add/update/removal semantics for FID changes, logout,
reinstall, and account deletion. No such endpoint or persistence schema exists
in the current backend.

Before implementation, the backend owner must approve the endpoint and storage
schema, authentication/role checks, multi-device behavior, removal semantics,
and how failed or delayed registration events are retried. Do not duplicate
backend-owned data in client preferences or write it directly from Flutter.

## Notification preferences

The profile screen currently presents notifications as a coming-soon item.
There is no preferences API, per-user preferences schema, or notification
delivery worker in this branch. `report_update` and `nearby_alert` are the two
notification type strings currently handled by Flutter; they are observed
client values, not an approved list of preference categories.

The backend and UI owners must decide the supported categories, defaults,
citizen/employee applicability, storage location, update/read API, and where
preferences are enforced in delivery. No preference types or storage fields
are invented here.

## Payload currently handled by Flutter

The current client recognizes only these data fields:

| Field | Requirement | Current behavior |
| --- | --- | --- |
| `type` | Required string: `report_update` or `nearby_alert` | Selects a client-derived route |
| `reportId` | Required valid report document ID | Validated before route construction |
| FCM `notification.title` | Optional | Included in the foreground message text |
| FCM `notification.body` | Optional | Included in the foreground message text |

`report_update` opens `/reports/{reportId}`. `nearby_alert` opens `/map` with
the report ID as a query parameter. Unknown types, missing fields, or invalid
IDs produce no route. A payload-provided `destination`, `notificationId`, or
other additional data is currently ignored for navigation; the client derives
routes rather than trusting arbitrary destinations.

Foreground messages show a SnackBar and offer a View action only when the
payload validates. A notification opened from the background or terminated
state is queued until session restoration completes. These behaviors have
unit-level route validation coverage; they have not been accepted with the
backend/UI owners or verified end-to-end on an Android device.

Before treating this as a shared contract, the backend owner must confirm the
type strings and `reportId` semantics. The UI owner must confirm route access
and user-visible behavior for each role. Additions such as notification IDs,
destinations, or extra data require an agreed schema and validation rules.

## Android and Gemini verification boundaries

The Android project has Firebase configuration for its configured application
ID, declares `POST_NOTIFICATIONS`, and disables FCM auto-init in the manifest.
The available Flutter devices in this environment are desktop and browsers;
no Android SDK/device/emulator is available. Permission prompts, registration,
delivery, and foreground/background/terminated taps therefore remain manual
device acceptance items.

Gemini uses the existing backend AI service and its existing evaluation
recorder. Unit tests can mock the provider and exercise image/input/provider
failure handling without network calls. A live evaluation requires an
approved, privacy-cleared labeled image set, a configured key/quota, and owner
approval; no live request or production hosted-AI enablement is implied by
these tests.

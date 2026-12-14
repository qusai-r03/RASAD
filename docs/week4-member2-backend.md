# RASAD - Week 4 Member 2 Backend Integration Guide

**Member:** Zahee  
**Responsibility:** Database, Firebase, Authentication, Geographic Assignment, Backend and Security  
**Implementation branch:** zahee  
**Verified implementation commit:** d71159a

## 1. Purpose

This document describes the trusted backend operations implemented
during Week 4 and their integration with the Flutter application.

The implementation supports employee complaint review, official
editing, citizen correction requests, protected correction images,
correction decisions, complaint reopening and geographic validation.

The existing Flutter Firestore transaction paths remain available
until the team completes the coordinated backend migration.

## 2. Technology stack

- Python 3.12
- FastAPI
- Firebase Authentication
- Firebase Admin SDK
- Cloud Firestore
- Firestore Security Rules
- Cloudinary
- LocationIQ
- Pillow

## 3. Authentication and authorization

All eight Week 4 endpoints require Firebase authentication.

Send the current Firebase ID token in the Authorization header.

```http
Authorization: Bearer <Firebase ID token>
```

The backend independently verifies the authenticated account,
stored role, account status and applicable report ownership or
employee city assignment.

Clients must not supply authoritative employee IDs, citizen IDs,
city assignments, audit identities or server timestamps.

Employee access requires all of the following.

- A valid authenticated Firebase account.
- An existing employee document.
- Employee role.
- Active account status.
- A valid stored cityId.
- A matching cityId on the complaint.

Citizen correction submission requires an active citizen who owns
the stored complaint.

Inactive and suspended accounts are denied.

## 4. API overview

| Method | Endpoint | Authorized actor |
|---|---|---|
| POST | /reports/{report_id}/review | Same-city employee |
| PATCH | /reports/{report_id}/priority | Same-city employee |
| PATCH | /reports/{report_id}/category | Same-city employee |
| PATCH | /reports/{report_id}/status | Same-city employee |
| POST | /reports/{report_id}/correction-requests | Citizen owner |
| GET | /reports/{report_id}/correction-requests/{request_id}/image | Citizen owner or same-city employee |
| POST | /reports/{report_id}/correction-requests/{request_id}/decision | Same-city employee |
| POST | /reports/{report_id}/location-proposals/{proposal_id}/validate | Same-city employee |

These endpoints supplement the existing authentication and citizen
report submission endpoints.

## 5. Official categories and priorities

Authorized official categories are:

- pothole
- garbage
- street_light
- water_leak

Authorized priorities are:

- low
- medium
- high

The original citizen category must remain unchanged.

Official corrections use officialCategory.

## 6. Initial complaint review

### POST /reports/{report_id}/review

Content-Type: application/json

Approval example:

```json
{
  "decision": "approved",
  "officialCategory": "pothole",
  "priority": "high"
}
```

Rejection example:

```json
{
  "decision": "rejected",
  "rejectionReason": "Insufficient supporting information."
}
```

A rejection requires a nonblank reason of at most 500 characters.

Initial review is restricted to eligible pending complaints.
Duplicate reviews are rejected.

The review and its audit event are committed atomically.

Audit document:

```text
reports/{report_id}/auditHistory/initial-review
```

Audit actions:

- complaint_approved
- complaint_rejected

## 7. Official priority editing

### PATCH /reports/{report_id}/priority

```json
{
  "priority": "high"
}
```

The complaint must already be approved.

The backend rejects invalid priorities and unchanged values.

Audit action: priority_changed.

## 8. Official category editing

### PATCH /reports/{report_id}/category

```json
{
  "officialCategory": "water_leak"
}
```

The original category remains unchanged.

The backend rejects attempts to modify unrelated fields.

Audit action: category_corrected.

## 9. Complaint status editing

### PATCH /reports/{report_id}/status

Start work:

```json
{
  "status": "in_progress"
}
```

Resolve the complaint:

```json
{
  "status": "resolved"
}
```

Allowed transitions:

| Current status | New status | Server timestamp |
|---|---|---|
| pending | in_progress | workStartedAt |
| in_progress | resolved | resolvedAt |

Direct pending-to-resolved transitions are rejected.

Direct reopening is rejected.

Citizen confirmation remains a separate citizen operation.

Audit action: resolution_changed.

## 10. Official editing audit history

Each successful official edit atomically updates the complaint and
creates one audit event.

```text
reports/{report_id}/auditHistory/{audit_id}
```

The complaint stores lastAuditId.

Audit fields:

- reportId
- actorUid
- cityId
- action
- oldValues
- newValues
- createdAt

Audited complaint values:

- priority
- officialCategory
- status
- workStartedAt
- resolvedAt
- citizenConfirmedAt

The audit captures the previous and resulting values.

Existing audit records must remain immutable.

## 11. Citizen correction submission

### POST /reports/{report_id}/correction-requests

Content-Type: multipart/form-data

| Field | Required | Description |
|---|---|---|
| reasonType | Yes | Correction type |
| reason | Yes | Nonblank reason, maximum 500 characters |
| image | No | Optional JPEG, PNG or WebP |

Supported reasonType values:

- incorrect_category
- incorrect_status
- incorrect_location
- other

Successful response example:

```json
{
  "success": true,
  "reportId": "report-001",
  "requestId": "AbCdEfGhIjKlMnOpQrSt",
  "status": "pending",
  "hasImage": true
}
```

Success status: HTTP 201.

Firestore document:

```text
reports/{report_id}/correctionRequests/{request_id}
```

Stored fields:

- reportId
- citizenId
- reasonType
- reason
- status
- createdAt
- hasImage
- imageFormat
- imagePublicId

The server derives citizenId from the authenticated account.

Image metadata must never be assigned directly by Flutter.

## 12. Correction image protection

Maximum upload size: 5 MiB.

Maximum decoded dimensions: 20 million pixels.

Supported formats:

- JPEG
- PNG
- WebP

The backend validates image contents using Pillow and rejects
invalid, oversized and animated images.

Cloudinary delivery type: authenticated.

Storage convention:

```text
rasd/corrections/{report_id}/{request_id}
```

Permanent correction image URLs are not stored in Firestore.

Legacy corrections without image metadata remain supported.

## 13. Correction image retrieval

### GET /reports/{report_id}/correction-requests/{request_id}/image

Successful response example:

```json
{
  "success": true,
  "imageUrl": "<temporary signed URL>",
  "expiresIn": 300
}
```

Access requires either:

- The active citizen who owns the complaint.
- An active employee assigned to the complaint's city.

The signed URL expires after 300 seconds.

The response includes Cache-Control: no-store.

Flutter must request a new URL when necessary and must not
permanently store or log signed URLs.

Anyone possessing a valid signed URL may use it until expiration.

When hasImage is false or absent, the frontend should hide the
image action.

## 14. Employee correction decisions

### POST /reports/{report_id}/correction-requests/{request_id}/decision

Accept a correction:

```json
{
  "decision": "accepted"
}
```

Reject a correction:

```json
{
  "decision": "rejected",
  "decisionReason": "The provided evidence is insufficient."
}
```

Accept and reopen:

```json
{
  "decision": "accepted",
  "reopenResolved": true
}
```

Rejection requires a nonblank decisionReason.

The maximum decision reason length is 500 characters.

The backend verifies the stored request identity, pending status,
complaint ownership and employee city.

Duplicate decisions are rejected.

The backend preserves original request information and attached
image metadata.

Acceptance alone does not automatically apply a category or
geographic change.

## 15. Reopening policy

Reopening requires all of the following:

- Accepted correction decision.
- Stored reasonType equals incorrect_status.
- Previously approved complaint.
- Complaint status equals resolved.
- Valid resolvedAt timestamp.
- Explicit reopenResolved request.

A successful reopening atomically applies:

```json
{
  "status": "in_progress",
  "resolvedAt": null,
  "citizenConfirmedAt": null,
  "lastCorrectionRequestId": "<request ID>"
}
```

The existing workStartedAt timestamp is preserved.

The correction decision and audit event are committed in the same
transaction as the reopening.

## 16. Correction decision audit

Audit path:

```text
reports/{report_id}/correctionRequests/{request_id}/audit/decision
```

Supported actions:

- correction_accepted
- correction_rejected

The audit stores the authenticated employee, complaint reference,
request reference, city, previous values, resulting values and
server timestamp.

A second decision cannot replace the existing audit.

## 17. Geographic proposal validation

### POST /reports/{report_id}/location-proposals/{proposal_id}/validate

This endpoint accepts an authenticated request with no request
body or query parameters.

The backend loads the existing proposal from:

```text
reports/{report_id}/locationProposals/{proposal_id}
```

Required proposal status:

```text
pending_geographic_validation
```

The backend verifies:

- Active same-city employee authorization.
- Approved complaint.
- Stored report and city references.
- Proposal author and creation information.
- Original coordinates still matching the complaint.
- Valid proposed coordinates.
- A genuine coordinate change.

Geographic lookup occurs outside the Firestore transaction.

Account permissions, complaint state and proposal contents are
rechecked before committing the validation result.

The correction resolver currently uses LocationIQ exclusively.
Synthetic GeoJSON fallback is disabled for this endpoint.

## 18. Geographic validation outcomes

| Outcome | Meaning |
|---|---|
| validated_same_city | Proposed coordinates resolve to the existing city |
| requires_transfer_review | Proposed coordinates resolve to another city |
| requires_geographic_review | Geographic assignment is unsupported or ambiguous |

Example response:

```json
{
  "success": true,
  "reportId": "report-001",
  "proposalId": "AbCdEfGhIjKlMnOpQrSt",
  "outcome": "validated_same_city",
  "issue": null,
  "applied": false,
  "resolvedAssignment": {
    "cityId": "amman",
    "cityName": "عمّان",
    "areaId": null,
    "areaName": null
  }
}
```

Validation audit storage:

```text
reports/{report_id}/locationProposals/{proposal_id}/validation/geographic
```

The proposal and complaint remain unchanged.

The validation record is currently backend-controlled. Frontend
access to validation results beyond the endpoint response requires
a separately agreed retrieval contract.

A successful validation does not automatically change the
complaint's official coordinates or city.

Unknown areas remain null.

An unavailable geographic service returns HTTP 503 without
finalizing the validation, permitting a subsequent retry.

## 19. Original report upload security

The existing POST /reports/ endpoint now validates:

- Firebase token revocation.
- Active citizen account.
- GPS coordinate validity.
- Maximum 5 MiB image size.
- Actual image decoding.
- Declared MIME and detected format consistency.
- Maximum 20 million pixels.
- Unsupported and animated image rejection.

The existing imageUrl response and original complaint storage
contract remain compatible with the Flutter application.

Authenticated delivery migration for original complaint images
remains a separate integration task.

## 20. HTTP error handling

| Status | Typical meaning |
|---|---|
| 200 | Operation succeeded |
| 201 | Correction request created |
| 400 | Invalid input or unsupported image |
| 401 | Invalid, missing or revoked authentication |
| 403 | Unauthorized account, ownership or city |
| 404 | Referenced resource or image unavailable |
| 409 | Invalid state, duplicate operation or stale proposal |
| 422 | Request schema or geographic validation error |
| 502 | External upload failure |
| 503 | Temporary service or configuration failure |

Flutter should display suitable localized messages.

A 409 response should normally trigger a refresh of the relevant
complaint or correction request.

Do not blindly retry a state-changing request after an uncertain
network outcome. Refresh the stored state first.

## 21. Firebase collection structure

| Path | Responsibility |
|---|---|
| citizens/{uid} | Citizen profile |
| employees/{uid} | Employee profile and city |
| reports/{reportId} | Complaint record |
| reports/{reportId}/auditHistory/{auditId} | Review and official edit history |
| reports/{reportId}/correctionRequests/{requestId} | Citizen correction |
| reports/{reportId}/correctionRequests/{requestId}/audit/decision | Correction decision audit |
| reports/{reportId}/locationProposals/{proposalId} | Proposed location |
| reports/{reportId}/locationProposals/{proposalId}/validation/geographic | Trusted geographic validation |

The simulated government database is a separate Firebase project.

Government collections:

- gov_citizens
- gov_employees

## 22. Government identity database security

Project: rasd-government-simulation

Dedicated rules file: firestore.government.rules

The intended policy denies all direct Firebase client reads and
writes, including clients with administrative custom claims.

Trusted backend access uses Google Cloud IAM through Firebase Admin.

Local development currently uses developer-user Application Default
Credentials.

Production deployment should use a dedicated least-privilege runtime
identity with only the necessary government database read access.

Government record matching and application phone OTP verification
remain separate checks.

## 23. Backend configuration

Required environment variables depend on the requested operation.

- LOCATIONIQ_API_KEY
- CLOUDINARY_CLOUD_NAME
- CLOUDINARY_API_KEY
- CLOUDINARY_API_SECRET

Optional verified geographic boundaries for the original submission
service may be configured using RASD_GEOJSON_PATH.

Do not configure synthetic fixtures as official geographic data.

Never commit credentials, private keys, user tokens or signed URLs.

## 24. Local API startup

From the project root, after configuring the appropriate authorized
Firebase environment and external service credentials:

```powershell
.\backend\.venv\Scripts\python.exe -m uvicorn backend.main:app --host 127.0.0.1 --port 8000
```

Interactive API documentation:

```text
http://127.0.0.1:8000/docs
```

OpenAPI schema:

```text
http://127.0.0.1:8000/openapi.json
```

Important: backend.main uses the configured RASAD and government
Firebase projects. Running it locally can access real services.

Use the isolated integration test modules for automated emulator
testing.

The older integration_preview application does not automatically
expose every Week 4 endpoint.

Flutter Web integration requires an appropriate local-origin CORS
configuration or a same-origin proxy. Verify this before browser
integration.

## 25. Team integration responsibilities

### Ghazal

- Connect correction submission to the multipart endpoint.
- Pass the Firebase ID token.
- Support optional camera-captured evidence.
- Request temporary image URLs only when required.
- Handle missing legacy image fields.
- Display localized errors and validation outcomes.

### Mohammad

- Coordinate official review and editing with trusted endpoints.
- Preserve original citizen information.
- Use the agreed correction decision and reopening contract.
- Refresh complaint state after conflicting decisions.

### Complaint lifecycle and audit integration

- Preserve timestamp and audit field compatibility.
- Display correction decision history.
- Preserve the existing citizen confirmation workflow.
- Keep reopening restricted to eligible correction decisions.

### Qusai and integration coordination

- Integrate the backend branch into the team integration branch.
- Verify Flutter and backend compatibility.
- Coordinate removal of direct client editing paths.
- Confirm production deployment configuration and approval.

## 26. Outstanding integration decisions

1. Final coordinated migration to backend-only employee writes.
2. Authenticated delivery migration for original complaint images.
3. Dedicated least-privilege production runtime identity.
4. Official cross-city transfer policy.
5. Authoritative administrative area boundaries.
6. Geographic validation result retrieval and application policy.
7. Integrated Flutter Web testing and deployment approval.

No production deployment is performed by this documentation.

## 27. Technical references

- https://firebase.google.com/docs/auth/admin/verify-id-tokens
- https://firebase.google.com/docs/firestore/manage-data/transactions
- https://firebase.google.com/docs/firestore/security/get-started
- https://firebase.google.com/docs/emulator-suite/connect_firestore
- https://firebase.google.com/docs/emulator-suite/connect_auth
- https://cloudinary.com/documentation/control_access_to_media
- https://docs.locationiq.com/docs/reverse-geocoding
- https://fastapi.tiangolo.com/tutorial/request-files/

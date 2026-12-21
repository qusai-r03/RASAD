# Weeks 5–6 — AI integration handoff (draft for team agreement)

Member 3 / Qusai. Development only, branch qusai. Gemini replaces model training.
Verified at 1fffff8 on Fedora: 59 AI unit tests and 263 Week 4 backend tests passed.
Live preview: five checks passed, including a real Gemini prediction and
prediction reference issuance with a 600-second lifetime. These are local
checks only. The team now requires actual shared-environment acceptance;
see [readiness review](member3-shared-environment-readiness.md).

## Contract implemented in preview

POST http://127.0.0.1:8000/ai/predict
Authorization: Bearer <Firebase ID token for active citizen>
multipart/form-data: image (one JPEG, PNG or WebP, max 5 MiB).
Use actual image MIME type. Backend verifies content, strips embedded metadata,
resizes for Gemini and keeps a digest of original bytes. The local backend
must be explicitly enabled with RASD_ENABLE_GEMINI_PREVIEW=true, demo-rasd
and the exact local emulator hosts. Never include GEMINI_API_KEY in Flutter.
Use only synthetic or privacy-cleared test images.

Example HTTP 200 (illustrative reference, not a usable ID):

```json
{
  "success": true,
  "aiPredictedCategory": "pothole",
  "aiConfidence": 0.95,
  "severity": "medium",
  "suggestedPriority": "medium",
  "requiresManualSelection": false,
  "predictionId": "opaque-server-generated-reference",
  "predictionExpiresIn": 600
}
```

Team-approved new category values: pothole, garbage, damaged_sidewalk, stray_dogs.
Unknown maps to null aiPredictedCategory; no priority is suggested for unknown
category, confidence below 0.70, or unknown severity. Low confidence also
requires manual selection. Confidence is not a calibrated probability.
The citizen always confirms or changes the category. Official category and
actual priority are employee decisions.

## Member 1 — Flutter

Use the response example only for isolated automated tests, not in the actual application. Call predict with the
current user's ID token. Show loading and allow manual selection after errors.
Keep exact original image bytes and opaque predictionId together. Discard
reference on image replacement, logout or expiry. Do not print tokens or IDs.
Do not send raw AI fields as trusted values. Handle all nullable fields.
401: authentication required; 403: active citizen required; 400: invalid image;
422: malformed/missing multipart input; 429: local quota; 502: provider failure;
503: disabled or unavailable; 504: provider timeout. Local quota responses
include Retry-After (seconds); provider quota responses may not. On failure allow manual selection and submission
where authentication and report validation permit. Avoid automatic retries.

## Member 2 — trusted report persistence (proposed, not implemented)

Coordinate a submission field predictionId (optional) on POST /reports/.
Use verified citizen UID and exact original bytes to look up trusted AI
fields. Current backend.ai.receipts.receipts.resolve(id, uid, image_bytes)
validates identity, image digest and expiry, but does NOT consume the ID.
The new consume(id, uid, image_bytes) method atomically validates and removes
a reference within one process. It is not yet connected to report saving.
Do not use it as a complete production save solution. Agree on atomic
single-use consumption and retry/idempotency, ideally with durable server-side
storage and transaction semantics. Never trust arbitrary client-supplied
AI fields. On missing/expired reference allow a manual report with no AI fields
after explicit client handling; reject forged or mismatched reference.
Keep existing citizenSelectedCategory, aiPredictedCategory, officialCategory,
category and priority. Proposed aiConfidence and suggestedPriority are nullable.
Do not overwrite original AI result when citizen or employee changes category.
Deny direct client writes to trusted AI fields. Coordinate rules and tests.

## Member 4 — evaluation

Prepare separately labeled, privacy-cleared images of each of the four
classes plus ambiguous/unrelated cases. Record ground truth, returned category
(including unknown), latency, subjective confidence and expected severity.
Measure confusion matrix, per-class precision/recall/F1, coverage and overall
accuracy (count unknown on known-class images as misses; report unknown cases
separately). Severity labels need a documented rubric and independent review.
Record API failures separately; do not treat provider confidence as accuracy.
No training dataset or model training required. Avoid duplicate test images.
Coordinate live requests with Qusai; do not exceed free-tier limits.

## Coordination blockers

Existing Week 4 uses pothole, garbage, street_light, water_leak in multiple
validators. Agree on new category rollout and legacy compatibility before
changing backend, Flutter, Firestore rules or statistics. The four proposed
categories are not yet supported throughout the application.
Production privacy, durable quota enforcement, atomic report/receipt persistence, real-image
evaluation, Firestore saving and Flutter integration remain outstanding.
The in-memory preview quota is 3 calls/minute, 20/rolling 24 hours, 30 seconds
per account, one concurrent call; resets on process restart. Not a billing cap.
Production backend and main remain unchanged.

References:
- https://ai.google.dev/gemini-api/docs/structured-output
- https://ai.google.dev/gemini-api/docs/rate-limits
- https://firebase.google.com/docs/auth/admin/verify-id-tokens

Evaluation tools and proposed pilot procedure: [week5-ai-evaluation.md](week5-ai-evaluation.md).

## Durable prediction receipt adapter — development candidate

Implemented on the qusai development branch in
backend/ai/firestore_receipts.py.

Proposed server-only collection: aiPredictionReceipts.

- Opaque prediction references are hashed before storage as document IDs.
- Receipts bind the authenticated citizen UID to the original image SHA-256.
- Expiration is enforced after 600 seconds.
- Provider explanations and original image bytes are not stored.
- Trusted AI fields override untrusted submission fields.
- Citizen selection, official category and actual priority remain independent.
- Report creation and receipt consumption are staged within one Firestore
  transaction.

Verification: 73 AI unit tests and 5 Firestore Emulator integration tests
passed on 2026-12-18.

The emulator tests verified atomic report creation, concurrent single-use
consumption, rollback after failed commit, persistence across service
instances and replay rejection.

Production integration is NOT enabled.

Before deployment, Member 2 and Member 3 must agree on:

1. Collection name and backend-only access.
2. Request idempotency and safe recovery after a lost response.
3. Cloudinary upload and rollback handling outside transaction retries.
4. Durable provider quota limits.
5. Receipt retention and TTL cleanup policy.
6. Shared category validation and legacy compatibility.

No production route, Firestore rules, hosted backend or shared database
was modified by this implementation.

## Durable AI quota — development candidate

Implemented in backend/ai/firestore_quota.py.

Proposed server-only document: aiQuota/global.

Draft internal limits:
- 3 reservations per rolling minute.
- 20 reservations per rolling 24 hours.
- 30-second cooldown per citizen.
- One active reservation lease.
- 120-second lease expiration.

Firestore transactions coordinate the quota between service instances.
Accepted reservations remain counted even when the provider fails.
Rejected reservations do not consume quota.
Stale lease releases cannot clear newer leases.
Corrupted quota state and backward clock movement fail closed.

Verification on 2026-12-18:
83 AI unit tests, 5 receipt emulator integration tests, and
6 quota emulator integration tests passed.

Production integration remains disabled.

Before deployment, confirm the provider timeout and retry policy,
lease expiration safety, privacy and retention requirements,
provider-side quota settings and backend-only document access.
These local limits do not guarantee a provider billing cap.

## Integrated durable AI preview

The existing emulator-only POST /ai/predict route now supports
Firestore-backed quota reservations and durable prediction receipts.

Explicit configuration:

RASD_ENABLE_GEMINI_PREVIEW=true
RASD_AI_DURABLE_PREVIEW=true
GCLOUD_PROJECT=demo-rasd
FIREBASE_AUTH_EMULATOR_HOST=127.0.0.1:9099
FIRESTORE_EMULATOR_HOST=127.0.0.1:8080

Verification on 2026-12-18:
83 unit tests, 5 durable receipt tests, 6 durable quota tests,
and 8 integrated route tests passed (102 total).

The integrated route tests use real local Auth and Firestore emulators,
synthetic images and a mocked Gemini provider.

Verified authenticated prediction, durable receipt persistence,
quota enforcement, failure handling, transactional report staging,
inactive account rejection and non-demo environment rejection.

Production backend registration remains disabled.
The actual report submission endpoint and shared-environment
acceptance are still pending.

## Hosted AI context — pending coordinated activation

The route now has a hosted execution path, disabled by default. The
shared backend owner must register the router only after agreeing on
report receipt consumption, deployment configuration and access policy.

Proposed server configuration:
- RASD_ENABLE_HOSTED_AI=true
- GEMINI_API_KEY set as a secret on the hosted backend only.
- Default Firebase Admin app and its Firestore client both resolve to
  rasd-5896e. Do not use the named government app for AI.
- No emulator host variables and no enabled preview flags.
- The existing durable quota and receipt stores are mandatory; failures
  return an error and never silently fall back to in-memory state.

No API payload changes. The existing predictionId is bound to the
authenticated citizen and original image bytes. Do not activate hosted
inference until Member 2's actual POST /reports/ can safely consume it.

Six isolated hosted-mode guard tests have been added. These are safety
checks only, not shared-environment acceptance. Actual hosted
registration, Firebase access checks, AI provider calls and end-to-end
submission remain pending.

FR-15: Employee review now reads nullable aiConfidence from the report
model and renders it when present. On 2026-12-18 Flutter analyze found no
issues and 40 targeted model/widget tests passed for commit 34ef5f6.
Actual persisted confidence and employee access remain to be verified
through the shared backend.

## Batch 3 • prediction decisions

The server defaults to the frozen v1 pilot prompt. RASD_AI_PROMPT_VERSION=v2
selects the evidence rubric in backend/ai/prompts.py for separate evaluation.
Unsupported versions fail closed before the provider call. Use the same version
across workers. Record it in evaluation notes. No change to the response schema.

| Evidence | Citizen selection | Suggested priority |
| --- | --- | --- |
| Unknown category or confidence below 0.70 | Manual | None |
| Known category at or above 0.70, unknown severity | Confirm or change | None |
| Known category at or above 0.70, known severity | Confirm or change | Low, medium or high matching visible severity |

A dog alone cannot establish danger. Unknown categories never carry severity.
The employee still makes the official decision. Never convert confidence into urgency.
One SDK attempt per reservation, with a 20-second HTTP timeout. Never auto-retry
429, 502, 503 or 504. Offer manual selection. For a deliberate retry respect
Retry-After. The existing per-account cooldown and global lease block repeated
and overlapping calls. These are rate limits, not permanent image deduplication.
Keep a single pending call per selected image. Reuse its unexpired result until
the user changes the image or account. Do not replay consumed prediction IDs.

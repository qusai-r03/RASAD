# Week 5 AI foundation (Member 3)

Development branch: qusai. Provider: Gemini API, replacing local model training.
Candidate model: gemini-3.5-flash-lite. SDK: google-genai 3.10.0.
A synthetic image smoke test on 2026-12-16 returned pothole, subjective
confidence 0.95, medium severity, 2.71 seconds and 1264 total tokens.
This single observation is not an accuracy measurement or proof of free quota.

## Proposed category contract (team coordination pending)

pothole, garbage, damaged_sidewalk, stray_dogs. The provider may also return
unknown; that is not a valid submitted complaint category. Week 4 still uses
street_light and water_leak in several validators; do not remove legacy support
or switch shared category validators until the team agrees on compatibility.

Preserve aiPredictedCategory, citizenSelectedCategory and officialCategory.
Proposed additional fields: aiConfidence and suggestedPriority.
Official category and priority remain employee decisions.

## Security and scope

The standalone service is not registered as a route. It does not write to
Firestore, send user data automatically or change Week 4 workflows.
GEMINI_API_KEY is supplied through the backend process environment only.
RASD_GEMINI_MODEL optionally selects a model; verify free-tier availability
before use. Never commit the key. Use synthetic or privacy-cleared images only;
review provider terms before enabling real citizen images.
The API layer must validate actual image content, authenticate active citizens,
apply quota protections, and bind prediction results to the submitted image
and account rather than trusting arbitrary client-supplied AI fields.
Priority policy, manual fallback, route registration and team integration
remain pending. The model confidence is uncalibrated.

## Local unit tests (mocked provider, no live requests)

    python -m unittest backend.ai.test_ai_service -v

References:
- https://ai.google.dev/gemini-api/docs/image-understanding
- https://ai.google.dev/gemini-api/docs/structured-output
- https://ai.google.dev/gemini-api/terms

## Emulator-only prediction route

POST /ai/predict, multipart field image, Firebase bearer token. Registered only
in backend.integration_preview, disabled unless RASD_ENABLE_GEMINI_PREVIEW=true
and the exact demo emulator settings are present. Use only synthetic or
privacy-cleared photos; metadata removal does not anonymize visible content.
JPEG pixels are resized to at most 1024 px per side, without EXIF metadata.
The prototype allows one concurrent call, three calls per minute globally,
20 per rolling 24 hours per process, and 30 seconds between calls per account.
These in-memory limits reset on restart and are not production quota controls.
HTTP 401/403/400/429/502/503 require manual fallback in the future Flutter client.
Provider errors are sanitized. The proposed 0.70 confidence threshold is not
calibrated. Unknown or low confidence implies manual selection and no priority
suggestion. Otherwise known severity maps to low/medium/high; unknown severity
produces no priority suggestion. Employee decisions remain authoritative.
No Firestore prediction persistence yet; see the prediction reference contract
below. Do not trust client AI fields when report saving is integrated. Production router remains unchanged.

Run offline tests:

    python -m unittest discover -s backend/ai -p "test_*.py" -v

## Live preview smoke check

Start fresh demo Auth and Firestore emulators using firebase.week4.emulator.json,
seed with tests/firestore/seed-city-preview.cjs, then run backend.integration_preview
on 127.0.0.1:8000 with the documented demo environment variables, GEMINI_API_KEY
and RASD_ENABLE_GEMINI_PREVIEW=true. Use a single backend worker.

    python -m backend.ai.live_preview_check --live

The explicit --live option authorizes one synthetic-image prediction, preceded
by four negative checks expected not to call the provider. The script does not
submit a report, persist a prediction, or print tokens. Its success validates
transport and response contract, not classification accuracy. Run once against
a fresh backend quota window. Provider-side SDK retries may occur.

## Prediction reference contract (emulator only)

On 2026-12-16, commit 4232f6e passed the authenticated live smoke check:
pothole, confidence 0.95, medium severity/priority, elapsed 2.27 seconds.
All four negative checks passed. This is not a real-image accuracy estimate.
The separate provider wire schema fixed the observed HTTP 400.

The next version returns predictionId (opaque random reference) and
predictionExpiresIn (600 seconds). The registry retains only UID, SHA-256
of original uploaded bytes, validated prediction, and expiration. It is
bounded to 256 records and lost on restart. No images are persisted here.
The future submission service must use the same original image bytes and
verified UID; resolve() returns server-trusted fields or rejects a mismatch.
This is a proposed handoff for Member 2, NOT a completed save integration.
References are not single-use yet: consumption, atomicity, retry/idempotency,
Firestore storage, and production durability remain to be coordinated.
If a reference expires or is absent, manual submission must remain possible.
Do not trust raw prediction fields sent by Flutter.

## Local single-use and failure handling

The registry now exposes consume(id, uid, image_bytes), which atomically
checks and deletes a matching reference under its process-local lock.
resolve() remains non-consuming for inspection. Failed binding checks do not
consume the reference. Do not confuse this with atomic Firestore persistence:
report submission integration remains pending, as do durable single-use and
idempotent retries across restarts. Provider quota, timeout and temporary
unavailability map to 429, 504 and 503 respectively; other provider failures
remain 502. Local quota responses carry Retry-After. No retry or billing
guarantee is introduced. The request schema and model are unchanged.

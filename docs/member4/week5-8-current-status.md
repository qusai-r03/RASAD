# Member 4 — Week 5–8 status and acceptance record

Date: 2026-12-28
Branch: `RASAD-mohammad-week7-8`
Status: implementation scaffold and evidence review; end-to-end acceptance is not complete.

## AI evaluation

The repository contains the evaluator and recorder under `backend/ai/`, the
evaluation plan in `docs/week5-ai-evaluation.md`, and the older evaluation
templates under `evaluation/`. The plan explicitly says the legacy 92-image
snapshot does not represent the current taxonomy: it lacks established
damaged-sidewalk and stray-dog pools. Current repository assets inspected for
this handoff are UI assets, not a privacy-cleared evaluation photo set.

No independent 20-image manifest, reviewed labels, live Gemini requests, or
per-image real results were available during this work. Accordingly, no new
accuracy, precision, recall, F1, confusion matrix, coverage, unknown-detection,
severity, or latency values are claimed. The synthetic five-case baseline in
`docs/week5-ai-evaluation.md` is historical development evidence only and must
not be presented as the independent photo benchmark.

Use the existing recorder and metrics implementation. Before live calls,
obtain four distinct privacy-cleared images per approved class plus four
unknown/ambiguous examples, independently label category and visible severity,
confirm the current endpoint/model/prompt and quota with the backend owner,
then record all successes and failures. Do not put images, FIDs, tokens, API
keys, or prediction IDs in Git.

Provisional severity rubric from `evaluation/docs/dataset.md`: low means minor
damage with ample passage; medium means partial obstruction; high means
near-total obstruction or a clear major hazard. Unknown or insufficient
evidence is ungraded. This is a visible-severity proxy, not official municipal
priority.

## FCM implementation review

Current local changes add `firebase_messaging: ^17.2.0`, Android 13+
`POST_NOTIFICATIONS`, disabled automatic messaging initialization, and Android
Firebase Installation ID support. `lib/core/services/fcm_service.dart` exposes
foreground/opened streams, initial-message lookup, explicit permission,
registration and unregistration using the current FID API. `README.md` records
that the backend must store FIDs and use the Admin SDK `fid` target.

The app now subscribes to opened messages and initial launch messages. It
queues a validated `report_update` or `nearby_alert` target until the restored
session is ready, then routes to the report detail or the existing targeted
shared map helper. Foreground notification payloads show an in-app SnackBar;
its View action uses the same validated routing path.

This is still not a verified working end-to-end delivery integration. A
repository review found no backend endpoint or schema for registering,
updating, or removing FIDs, and no agreed client preference contract. Do not
persist FIDs in client-owned preferences or invent a second storage path;
backend-owned persistence is blocked until the backend owner defines an
authenticated endpoint, account binding/ownership, authorization, and removal
semantics. The app currently does not consume the registration streams or
bind registration to sign-in/sign-out.

The local payload contract currently expects `type` to be `report_update` or
`nearby_alert` and a `reportId`; confirm those names with the backend/UI owners.
FID sending support also needs confirmation against the team's installed Admin
SDK version before backend implementation. Real-device delivery remains open.

## Verification attempted

| Check | Result |
|---|---|
| Git branch/status | Confirmed `mohammad-week7-8`; existing local edits preserved |
| `git diff --check` | No whitespace errors; Git reports LF-to-CRLF notices for generated platform files |
| `flutter analyze` | Passed with no issues after notification routing changes |
| `flutter test` | 796 passed |
| Focused notification destination + shared map tests | 13 passed |
| `py -3 -m unittest backend.ai.test_evaluation_report -v` | 5 passed |
| `py -3 -m unittest backend.ai.test_evaluation -v` | Blocked: missing `Pillow` (`ModuleNotFoundError`) |
| Live Gemini / FastAPI | Not run: no approved independent dataset/confirmed live endpoint and quota evidence in this session |
| Real Android FCM | Not run: no device-delivery evidence captured |

## Integration acceptance still required

- Run `flutter analyze` and the complete Flutter suite and preserve exact output.
- Run the evaluator's unit tests with the project's Python environment.
- Wire FCM registration and message streams into authenticated account lifecycle;
  remove the old account's registration on sign-out/account switch and handle
  registration changes.
- Confirm backend FID storage, authorization, deduplication, and status/nearby
  payload contracts with the responsible member.
- Validate notification settings and navigation (report detail and targeted
  map) with the UI owner, including cold start after auth restoration.
- Run the independently labeled Gemini pilot within provider quotas and publish
  metrics only from recorded live results.
- Run the integrated flows on a real Android device and attach screenshots/logs
  as evidence. No APK/demo build or real notification evidence is claimed here.

The FCM foundation is preserved in local commit `0429638`. No merge, reset,
or clean was performed during this handoff.

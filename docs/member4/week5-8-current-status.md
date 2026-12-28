# Member 4 — Week 5–8 status and acceptance record

Date: 2026-12-29
Branch: `RASAD-mohammad-week7-8`
Status: client implementation and offline verification complete; shared backend
contracts and end-to-end acceptance remain blocked.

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

## FCM implementation and integration blockers

The FCM foundation is in local commit `0429638`. It adds
`firebase_messaging: ^17.2.0`, Android 13+ `POST_NOTIFICATIONS`, disabled
automatic messaging initialization, and Firebase Installation ID support.
`lib/core/services/fcm_service.dart` exposes foreground/opened streams,
initial-message lookup, explicit permission, registration and unregistration.

The app now subscribes to opened messages and initial launch messages. It
queues a validated `report_update` or `nearby_alert` target until the restored
session is ready, then routes to the report detail or the existing targeted
shared map helper. Foreground notification payloads show an in-app SnackBar;
its View action uses the same validated routing path.

This is not a verified end-to-end delivery integration. The app does not yet
consume the FID streams or bind registration to sign-in/sign-out. The backend
has no endpoint or schema for registering, updating, or removing FIDs; it also
has no notification-preferences API or delivery enforcement. Firestore rules
deny direct client writes to account profiles, and the existing authentication
service can resolve UID/role from a verified Firebase token. Do not persist
FIDs in client-owned preferences or invent parallel storage.

The client currently expects `type` to be `report_update` or `nearby_alert`
and a valid `reportId`; these values are not yet approved as a shared payload
contract. It derives routes and ignores a supplied `destination`. See
`notification-contract.md` for the observed payload behavior and the exact
backend/UI decisions required. Real-device delivery remains open.

## Acceptance state

- **Implemented:** FCM client scaffold, validated payload-to-route mapping,
  foreground message action, and deferred tap routing until session restore.
- **Tested:** Flutter analysis/full tests and offline AI service, route,
  evaluator, and report tests; exact results follow.
- **Integration pending:** Authenticated backend FID lifecycle, notification
  preferences, and backend/UI approval of payload types and destinations.
- **Requires physical device:** Android permission prompt, FID registration,
  actual message delivery, and foreground/background/terminated tap flows.
- **Blocked by external dependencies:** Backend/UI contract decisions, Android
  SDK/device availability, and an approved dataset/key/quota for live Gemini.

## Verification attempted

| Check | Result |
|---|---|
| Git branch/status | Confirmed `RASAD-mohammad-week7-8`; generated Linux/Windows registrant files remain modified locally and are excluded |
| `git diff --check` | No whitespace errors; Git reports LF-to-CRLF notices for generated platform files |
| `flutter analyze` | Passed; no issues found |
| `flutter test` | 797 passed, 0 failed |
| Focused notification destination tests | 6 passed, 0 failed |
| Offline AI service/routes/evaluation/report tests | 48 passed, 0 failed in a temporary Python 3.12 environment |
| Live Gemini | Not run: no `GEMINI_API_KEY`, hosted-AI flag unset, and no approved independent dataset/quota evidence |
| Android Firebase configuration | Google Services file exists and matches the Android application ID |
| Real Android FCM | Not run: no Android SDK, `adb`, device, or emulator; Flutter exposes desktop/browser devices only |

## Integration acceptance still required

- Agree an authenticated FID endpoint and backend-owned multi-device storage,
  including account-switch/logout, registration changes, reinstall, and
  account-deletion behavior.
- Agree preference categories, user/role applicability, storage, and delivery
  enforcement with backend/UI owners.
- Approve payload fields/type strings with backend/UI owners and validate
  report-detail/map navigation on a cold start after auth restoration.
- Run the independently labeled Gemini pilot within provider quotas and publish
  metrics only from recorded live results.
- Run the integrated flows on a real Android device and attach screenshots/logs
  as evidence. No APK/demo build or real notification evidence is claimed here.

The FCM foundation is preserved in commit `0429638`; the current branch head
before this update is `65be4b4`. No merge, reset, or clean was performed.

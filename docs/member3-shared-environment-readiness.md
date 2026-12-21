# Member 3 — shared environment readiness review (2026-12-17)

> Historical snapshot at 4dfa426. For the current branch checklist, map and AI integration gaps, see the [Member 3 acceptance guide](member3/README.md). The findings below describe the earlier revision.

The team now requires functional acceptance against rasd-5896e and
rasd-government-simulation using the actual deployed application/backend.
Isolated unit and emulator tests remain regression/safety checks, not evidence
of shared-environment completion. No destructive testing on shared databases.
This review is source inspection, not a live deployment or shared database audit.

Reviewed qusai at 4dfa426, main at e1dfb19, and Zahee at 0d23932.
Prior evidence: 322 backend tests passed on Fedora, five live Gemini preview
checks passed, five synthetic classification requests succeeded. Week 4
integration record describes 12/13 local browser scenarios and deferred
correction evidence display. These are not shared-environment acceptance.

## Scope and open acceptance gates

| FR | Source evidence / gap | Acceptance still required |
| --- | --- | --- |
| FR-04, FR-13, FR-27, FR-28 | Role/routing and report access implemented; default city cutover remains opt-in in qusai. | Actual citizen/employee session, own reports, same-city restrictions and forbidden actions against deployed rules. |
| FR-09 | Gemini adapter and POST /ai/predict implemented only in integration_preview; routes.py refuses non-demo project. backend/main.py does not register AI router. | Hosted authenticated inference with server secrets, bounded quota, durable trusted result, actual camera workflow. |
| FR-10, FR-11 | Category confirmation still uses mock AI; report creation sets aiPredictedCategory and officialCategory to null; no predictionId form field or atomic consumption. | Ghazal/Zahee integration, confirm/change/manual path, preserve independent fields and reject forged/mismatched/expired/replayed reference. |
| FR-15 | ReportCategoryComparison renders three independent categories with legacy fallback; ReportModel has no aiConfidence. | Persist and render trusted confidence when available; inspect actual report and employee access. |
| FR-16, FR-17 | Trusted employee routes exist; report details retains opt-in preview/legacy paths. Review/category validators, Flutter service, rules and statistics still use old four categories. | Actual approve/reject/edit/status/LocationIQ flow; remove fake-success paths in final configuration; verify new categories and legacy reads. |
| FR-18, FR-19, FR-20 | Atomic audit and correction operations implemented, local integration checked; evidence display deferred. | Actual persisted audit, authorized Cloudinary evidence retrieval and correction decision/reopening, refresh/restart. |
| FR-21 | Approved statistics getter still recognizes old category set. | Shared data checks with approved new and historical categories, coordinate dashboard changes. |
| FR-26 | Local provider error/timeout/quota handling; real UI manual fallback pending. | Hosted error handling and idempotent actual submission. |
| FR-14, FR-22–24 | Planned later map, saved-place and notifications scope. | Implement against shared data when due; not counted as Week 5–6 complete. |

Other team findings: add_report_screen.dart exposes Gallery contrary to FR-07
(Member 1); final authentication is National ID + Password with no Username
(Member 2 / Member 1). No changes to those owners' files in this review.

## Coordination before implementation

The approved new AI/citizen categories are pothole, garbage, damaged_sidewalk,
stray_dogs. Unknown is an inference outcome, not a selectable complaint category.
Agree with all owners on exact storage/API keys, legacy street_light and
water_leak handling in official editing and historical statistics, and the
trusted aiConfidence field. Never fabricate legacy AI values or rewrite old
reports simply to force a new label.

Zahee's reviewed branch now has Render configuration and shared runtime
changes; render.yaml starts backend.main and has no Gemini secret declaration;
hostedBackendUrl remains empty in the reviewed commit. No durable prediction
storage or atomic report consumption is present in the reviewed changes.
Do not modify shared startup files on qusai independently or enable a
production prediction route backed by in-memory receipts. Coordinate server-only
storage, atomic single-use report creation/idempotency, durable limits,
provider cost controls and deployed rules before enabling inference.
No API credentials in Flutter or Git.

## Non-destructive shared acceptance sequence (after coordinated deployment)

1. Confirm deployed revision and HTTPS base URL; confirm actual Firebase
   projects and deployed rules via owner-authorized checks, without printing
   credentials or personal records.
2. Use explicitly designated test accounts and unique owned test reports;
   never edit/delete other members' records. Obtain permission before any
   billable inference or upload and check Gemini quota/terms.
3. Camera capture, GPS, authenticated prediction, confirmation/change and
   manual fallback, submit to Cloudinary and Firestore, reopen after restart.
4. Review as an assigned employee; inspect original and official fields,
   confidence, approve/reject, edit category/priority/status/location and audit.
   Verify forbidden actions with designated accounts/fixtures, not arbitrary
   shared data; destructive/concurrency stress suites remain isolated.
5. Verify correction image access, correction decision and reopening, citizen
   tracking and authorized statistics. Record test IDs privately, pass/fail
   and deployment revision. Never publish tokens, national IDs or photos.
6. Keep independently labeled real-photo evaluation separate from synthetic
   results. Do not claim real-world accuracy from the synthetic pilot.

## Current conclusion

Implementation exists for much of Member 3's earlier scope, but shared
environment acceptance is unverified. Do not mark the seven previous
implementation-complete AI tasks as production-complete. No production writes,
deployment, rule changes, or provider calls made in this review.


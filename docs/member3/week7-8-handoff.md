# Member 3 — Weeks 7–8 map and proximity handoff

Base: integration/week5-6-backend at 652dacfd (Week 5–6 integrated code).
The team agreed to use hosted Gemini instead of training an on-device classifier.
This branch does not alter that decision, Firestore rules, schema, Render
configuration, saved-place CRUD, FCM, or the Week 5–6 integration branch.

## Independent work and acceptance

| Plan item | Implementation / acceptance |
| --- | --- |
| Shared map, both roles, approved reports, colors, markers and filters (1–5) | Existing shared map endpoint and Flutter UI; now supports a targeted public-map link. Both roles still require authentication. Live role-based map evidence was reported separately; new targeted links passed the Windows Flutter suite at 1e02e2d. Live alert navigation is still pending. |
| Distance, 500 m, invalid coordinates and GPS accuracy (6–8) | Pure proximity helper with approval candidates per owner, tested on isolated data. Trusted saved-place events and notification persistence still belong to Member 2. |
| Employee Home statistics and official categories (9) | Existing implementation and employee decision regression passed at 158465a; validate against controlled live records as part of joint acceptance. |
| AI accuracy and priority (10) | Gemini flow reported working by Qusai; independent real-photo evaluation remains with Member 4. |
| Employee approval/rejection/category/status (11) | Existing operations and regression tests passed at 158465a; designated live fixtures and durable audit verification remain joint acceptance. |
| Documentation and demo (12) | This handoff and existing acceptance guide; capture final evidence after integration. |

## Contract: Member 2 — approved-report proximity candidates

Use `backend.reports.proximity.match_approved_report(report, saved_places)` from
trusted backend code, not directly from the client. It returns a dictionary
keyed by recipient UID, containing a `Match` with report_id, chosen place_id,
distance_m and boundary_uncertain. There is at most one nearest enabled place per
owner and report (ties are ordered by place ID). The default radius is 500 m,
inclusive; distance is measured between observed centers in metres, not by road
distance. An explicitly validated radius may use the existing radius_m option;
Member 2 owns the actual validated product limit and storage schema.

- Inject reportId from the trusted document ID, not a submitted field.
- Only approved reports currently pending or in progress are eligible.
- Do not silently use the old GPS when any official coordinate has been set
  but the official pair is invalid/incomplete. Map and proximity now agree.
- A missing or invalid accuracy estimate is unknown, not zero. Do not enlarge
  the 500 m radius because of uncertainty.
- Construct each SavedPlace from validated owner-scoped records. Enforce the
  three-place limit, active accounts, ownership, notification preferences and
  any chosen radius policy in the trusted storage/trigger layer.
- Invoke after a committed approval transition, not for every report read or
  status refresh. Persist a unique recipient/report/type event key with atomic
  deduplication and secure delivery. Reopening/reprocessing must not duplicate
  the original nearby alert. This helper alone cannot enforce durable delivery.
- Never include another user's saved-place coordinates or private report data in
  an alert payload. No FCM sends, database writes or notification record schema
  are implemented by this pure helper.

## Contract: Members 1 and 4 — map navigation

For an authenticated session restored by the app, call
`context.go(reportMapLocation(reportId))` using the helper from
`lib/features/map/shared_map.dart`. The resulting relative location is
`/map?reportId=<URL-encoded document ID>`. Cold-start notifications must be
queued by Member 4 until the app has an authenticated/restored session.
Never accept arbitrary navigation URLs from an alert; extract only the
validated report ID and build this local destination.
Malformed/duplicate query parameters open the ordinary map. The map uses the
existing authenticated approved-pin endpoint only. A valid target centers
the exact marker, including overlapping pins, and displays public metadata
only. If the target is no longer approved, unavailable or invalid, the public
map shows an unavailable message without retrieving private report details.
A failed load permits retry without losing the intended target. Normal
Citizen Home “View on Map” opens the shared map; no fake nearby alerts are shown.

Status-change notifications for an owner's own report remain a separate
Member 2/4 flow and can use the existing authorized report detail route.

## Verification and next steps

- Local Python: `python -m unittest backend.reports.test_proximity -v` —
  16/16 passed; no live providers or Firebase.
- Flutter tests: `flutter test --no-pub test/shared_map_test.dart` covers
  target links, authorization-safe absence, overlapping markers, retry, filtering,
  and previous map behavior. Flutter SDK is not available in the development
  workspace; run these tests and `flutter analyze` on the Windows device before
  merging. No live FCM or Android delivery is claimed.
- Integrated Week 5–6 baseline as reported by Qusai: backend 695, Flutter 781,
  evaluator 12, all passed. Windows evidence for commit `1e02e2d`, reported 2026-12-24: 16/16 targeted Python proximity tests, Flutter analyze clean, and 785/785 Flutter tests with `ENABLE_CITY_ARCHITECTURE=true` and `ENABLE_ROUTE_CHECK=true`. This is not a new full backend run.
- Coordinate shared saved-place schema with Zahee and FCM navigation with
  Mohammad; citizen cards and alerts remain Ghazal's UI responsibility.
- Run DS01–DS03, MP01–MP03 and EM02–EM08 on designated test data, then record
  the results in the acceptance register. Do not test destructive operations
  using another user's data.

## Follow-up: employee decision consistency

Two synthetic snapshot regression tests extend the existing acceptance scenarios:

- `test/member3_acceptance_test.dart`: reloads employee Home through approval,
  rejection, official category/priority edit, work started and resolution; verifies
  city and area counters, official-category ranking, and preserved original
  AI and citizen categories.
- `backend/reports/test_shared_map.py`: verifies the public map and nearby-alert
  candidate helper agree on approval and location; resolved pins remain on the
  public map but are not new nearby candidates. Private classification fields
  are not published.

These tests exercise read-side projections, not real decision writes, audit
persistence or notification delivery. Both new tests passed in the Windows run at `158465a`. Use EM03–EM05, EM08 and MP01 on
designated fixtures after the team integration. The legacy dataset on
`mhmmad` uses outdated complaint categories; keep it separate from the current
taxonomy and do not merge the branch wholesale. The independent real Gemini
evaluation and Android FCM delivery remain open.

## Windows verification — 2026-12-24

Qusai's reported PowerShell output for commit
[`158465a`](https://github.com/qusai-r03/RASAD/commit/158465a7252ff8fd8f832ac65e882cda59fcea8d):

| Command | Result |
| --- | --- |
| `python -m unittest backend.reports.test_shared_map backend.reports.test_proximity -v` | 25/25 passed (0.306 s) |
| `python -m unittest discover -s backend -p "test_*.py"` | 700/700 passed (9.184 s) |
| `flutter analyze` | No issues found |
| `flutter test --no-pub --dart-define=ENABLE_CITY_ARCHITECTURE=true --dart-define=ENABLE_ROUTE_CHECK=true` | 786/786 passed |

The Gemini failure-path diagnostics in the backend output did not fail the test
suite. They do not establish live Gemini accuracy or current uptime.
The targeted Python tests are a subset of the 700-test backend run, not
additional tests. This records user-reported results for the tested code, not
a new execution or deployment.

### Remaining joint acceptance gates

- Member 2: saved-place ownership/limits, trusted notification persistence,
  approval event and durable deduplication; integrate the proximity helper.
- Member 1: saved places and nearby-alert UI, including map target navigation.
- Member 4: independent model evaluation with the current taxonomy, real
  Android FCM delivery and cold-start navigation evidence.
- Member 3: merge reviewed member branches after their handoffs, rerun full
  suites, verify city-scoped employee statistics, approve/reject/update and
  audit histories, map states, proximity notification integration, and collect
  final demo evidence. Do not deploy or merge main until the team approves
  the integrated candidate.

Independent Member 3 automated verification is complete on this branch as
of the tested commit. Shared acceptance, real notifications, evaluation and
release readiness remain pending.

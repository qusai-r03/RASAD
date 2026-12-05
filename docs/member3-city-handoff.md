# Member 3 — City architecture handoff

Baseline f8157eb. Branch qusai only; no merge, migration or production deployment performed.

## Verified evidence (local results supplied by Member 3)
- Targeted Flutter analyze for ReportService, ReportDetailsScreen, CityCorrectionRequestsPanel: no issues.
- Flutter suite: 112 passing before lint-only change.
- Unified regression: 116 passing checks on firestore.city.unified.candidate.rules (30 review, 32 edits, 28 location proposals, 26 correction decisions).
- Earlier separate candidates: 56 legacy, 51 city, 40 operations checks. Historical total across suites 375 (not unique assertions, not a single full integration run).
- Manual previews for initial review and location proposals reported passing; unified correction/atomic edit UI end-to-end still to verify.

## Integration boundaries
Keep Ghazal's employee dashboard, area statistics and EmployeeHomeService. Preserve getEmployeeCityAssignment(employeeUid), getEmployeeCityId(employeeUid), getEmployeeCityName(employeeUid), getEmployeeReports(cityId), approvedStatisticsCategory. City assignment is server-derived. No municipality fallback. Missing area remains unassigned. Do not replace Member 2's geo dataset or Member 4's status/history UI.

Shared files to reconcile selectively:
- lib/models/report_model.dart
- lib/models/employee_city_assignment.dart
- lib/core/services/report_service.dart
- lib/features/complaints/screens/reports_screen.dart
- lib/features/complaints/screens/report_details_screen.dart
- lib/features/complaints/logic/ and widgets/ (review, geography, correction, access loader as applicable)
- firestore.city.unified.candidate.rules and firebase.city.unified.emulator.json (test only)
- tests/firestore/run-unified-regression.cjs and its four suites
- tests/firestore/seed-city-preview.cjs and lib/main.dart demo project configuration

## Remaining release blockers
- Member 2: verified geographic assignment, report creation authorization, city migration, trusted location application and transfer policy; candidate deliberately denies report creation and geographic changes. Do not infer city from legacy municipality.
- Member 4: connect status/confirmation/notes/history UI to audited operations; agree history projection. Report auditHistory and correctionRequests/{id}/audit/decision are separate. Reopening clears current resolvedAt/citizenConfirmedAt while preserving previous values in decision audit; workStartedAt retained. Decide whether current cycle needs separate start timestamp.
- Team: validate final authentication contract (demo currently National ID), privacy of reviewer/decision metadata visible in parent/request documents, correction request schema and lifecycle (acceptance does not apply category/location automatically), approved-only edits/proposals, 500-character reason limit, cross-city transfer policy.
- Unified rules regression currently covers four suites only; add read/query authorization and employee note regression against unified rules and actual merged dashboard fixtures. Old city/operations suites include obsolete direct-write expectations; do not change assertions merely to obtain a pass.
- No trusted backend endpoint or final production rules have been delivered. Client atomic operations are enforced by emulator candidate rules; server application of geographic correction remains unimplemented.
- Manual unified UI verification and final integration branch testing remain required. No claim of production readiness.

## Reproduce
Stop existing emulators before automated tests; suites clear synthetic data.
```powershell
flutter analyze lib/core/services/report_service.dart lib/features/complaints/screens/report_details_screen.dart lib/features/complaints/widgets/city_correction_requests_panel.dart
flutter test
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/run-unified-regression.cjs"
```
Manual session:
```powershell
firebase emulators:start --config firebase.city.unified.emulator.json --project demo-rasd --only auth,firestore
```
Separate terminal: node tests/firestore/seed-city-preview.cjs
```powershell
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_REPORTS_PREVIEW=true --dart-define=ENABLE_CITY_OPERATIONS_PREVIEW=true --dart-define=ENABLE_ATOMIC_REVIEW_PREVIEW=true --dart-define=ENABLE_ATOMIC_EDITS_PREVIEW=true --dart-define=ENABLE_LOCATION_PROPOSALS_PREVIEW=true --dart-define=ENABLE_CORRECTION_DECISIONS_PREVIEW=true
```
Synthetic employee Amman 9000000001; Irbid 9000000002; citizens 9000000003 and 9000000004; password LocalDemo123!.
Check employee report approval, priority/category audit, citizen request submission and decision, location proposal persistence, same-city isolation, dashboard refresh after changes. Reopen end-to-end requires a resolved fixture or Member 4 status UI; do not claim it has been manually exercised without evidence.

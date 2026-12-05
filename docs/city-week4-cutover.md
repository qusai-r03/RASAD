# Member 3 — City / Week 4 cutover checklist

Base inspected: 67e5b3d, qusai. This is a targeted compatibility audit, not a whole-repository search or an end-to-end security certification.

## Current state

| Component | Existing behavior | Cutover requirement |
|---|---|---|
| ReportModel | Reads cityId, cityName, areaId, areaName and history; retains municipalityId | Remove legacy field only after verified migration and removal of callers |
| ReportService | New city query and employee assignment; separate legacy municipality methods | Switch all consumers, remove legacy methods; integrate Member 4 methods |
| ReportsScreen | Calls getEmployeeMunicipalityId and getLegacyMunicipalityReports | Switch to getEmployeeCityAssignment / getEmployeeReports after rules and data are ready |
| EmployeeHomeService | Legacy municipality loader on qusai | Use Ghazal's city-aware version including area/statistics implementation |
| features/home/employee_home_screen.dart | Legacy municipality header | Coordinate city display with Member 1 |
| profile_screen.dart | Legacy municipality display | Display city metadata, coordinate with profile owner |
| role_permissions.dart / router.dart | viewMunicipalityReports permission | Rename consistently to viewCityReports across all callers at cutover; route guard is not data authorization |
| firestore.rules / firebase.json | Active legacy rules configuration | Integrate and test candidate rules, Member 4 operations, backend policy; only then switch configuration with team approval |
| Week 4 review/location/correction logic | Local preview and pure validation | Keep logic; add trusted city authorization, atomic writes and audit before activation |

The candidate uses lowercase ASCII city IDs with optional underscore/hyphen separators; the current client rejects blank and padded IDs but does not enforce that complete pattern. Agree on one canonical ID convention with Member 2 and align validation before cutover.

## Trusted Week 4 operations

Every official review, priority/category edit, correction request decision, location correction and resolution change requires a fresh check of the authenticated active employee's stored city and the stored report city. Check the linked request identity and pending status for correction decisions. Never trust city or reason type supplied by the client. Preserve original submitted GPS/photo/description/category and AI prediction. Record audit changes atomically, including original and new city/area for authorized transfers. The current candidate allows direct single-field priority/category updates for isolated Week 3 tests; this is NOT the final Week 4 audit-enforced path.

For location corrections, recompute geographic assignment on the trusted backend. No automatic cross-city reassignment; require an explicit transfer policy. A correction that cannot be assigned a valid city must be reviewed rather than granted access to another city. Reopening an approved resolved complaint remains a separate eligible incorrect-status correction decision (proposed target in_progress); do not enable direct reopening.

## Release gates

- [ ] Member 2 confirms City ID convention, geographic dataset and trusted operations.
- [ ] Migration reassigns reports from verified GPS and employees from approved assignments; no municipality-to-city string-copy assumption.
- [ ] Member 4 supplies compatible status/timestamp, confirmation, notes and audit operations.
- [ ] Integrate Member 1 dashboard and agreed statistics policy; preserve her service.
- [ ] Switch ReportsScreen and employee profile/permission consumers; remove legacy queries and fields after migration.
- [ ] Integrate rules and remove single-field review bypass; ensure final Week 4 official edits cannot bypass audit.
- [ ] Run Flutter analyzer, full tests and unified emulator tests, including missing city, cross-city reads/writes/notes/reviews/corrections and concurrency/audit rollback.
- [ ] End-to-end: real GPS submission -> trusted assignment -> city employee dashboard -> review -> resolution -> citizen confirmation, plus correction and location workflows.
- [ ] Team approval before production configuration change or deployment.

Verified locally by user at 67e5b3d: 99 Flutter, 56 legacy Firestore and 51 candidate city rule tests passed. No new production writes or rules deployments. Separate test suites are not proof of integrated authorization.

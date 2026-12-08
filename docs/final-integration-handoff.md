# RASAD – Member 3 integration handoff (2026-12-08)

Status: local integration verified; production release NOT approved. Proposed integration base: qusai. No merge, production writes or rules deployment performed.

## Branch snapshot
- qusai: 54a861724d78efb0068797f5411888dcd145f625
- zahee: fd94ce8a34cbba0e67967a579365ccc032d1ed1f
- mohammad: b7c6b063d371ca84404e60f8940f897b79053db4
- ghazal-city-architecture: e40b397459c33c18ac830dc27242a3662e436869
- main: 9e60b16a25950797b25e189c76387b335544accf

Branches remain divergent; imported changes are selective, not a full merge. Do not overwrite shared rules or services blindly.

## Evidence
- Flutter: 159 passed at c160b02; targeted analyze clean after 6f07fcd; final cutover regression at 5a1d131 confirmed by operator, raw logs not supplied.
- Firestore: 190 checks in earlier unified regression; final canonical rules regression confirmed by operator.
- Python backend: 35 tests passed; inventory unit test: 1 passed.
- Local backend E2E: 9 checks passed with actual emulator-issued tokens and Firestore emulator; synthetic boundaries and temporary image storage, not live Cloudinary/LocationIQ.
- Chrome manual: backend-generated report visible, approved, started, resolved, citizen confirmed; audit events visible. Image display fixed and verified. Citizen local submission and details navigation verified. No claim that every remaining manual edge case or production path was exercised.
- Aggregate read-only production inventory: one active employee and one report, both amman; area unknown accepted; old test report has legacy review/status inconsistency and missing work/resolution timestamps. Operator confirmed it is a test report. No geographic migration indicated for scanned records. No data changed. Reset/archive only with team approval, never invent historical dates.

## Integration decisions
Use Zahee's city registry, LocationIQ and verified GeoJSON fallback. Unsupported new locations rejected; unknown area stays null. Employee authorization uses cityId only; citizen access remains own reports. Atomic review, edits, confirmation and reopening retained. Location correction is a proposal, not direct reassignment. Canonical firestore.rules contains unified city rules; legacy backup retained. ENABLE_CITY_ARCHITECTURE=true activates unified client. Do not deploy rules alone.

## Remaining team work
- Main already contains real-photo/GPS submission components: lib/features/complaints/screens/add_report_screen.dart, category_confirmation_screen.dart, location_confirmation_screen.dart, and lib/core/services/report_submission_service.dart. Preserve and integrate them rather than replacing with the local synthetic preview. Category screen explicitly uses mock AI; normalize Arabic display labels to agreed canonical category identifiers, validate input and API URL, require HTTPS for remote production endpoints, test real photo and GPS permissions. Review Flutter dependencies and platform settings. Local preview remains test-only.
- Zahee: verify real service configuration, geographic contract, supported city IDs, backend authentication with genuine production Firebase token, and agreed test report reset/archive; keep credentials outside repository.
- Ghazal: verify dashboard/area policy against SRS, reconcile Android debug initialization and platform Firebase project IDs, and confirm latest UI changes.
- Mohammad: reconcile report workflow and model with canonical geographic fields, keep audited operations, no municipality fallback, verify actual submitted report flows.
- Qusai: coordinate integration review, preserve canonical rules and audit, verify current main-only and teammate-only changes, rerun final regression after actual merge. Review real-photo/GPS flow alongside team.
- Team: reconcile login contract, category taxonomy, area statistics inclusion policy, production service URLs, Firebase project IDs, release/rollback plan. No production cutover until genuine token and real service E2E pass and team approves.

## Local reproduction
Start unified Firebase Auth and Firestore emulators using firebase.city.unified.emulator.json, seed only a fresh session, start backend.integration_preview as documented in local-backend-integration.md. Run:
```powershell
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_ARCHITECTURE=true --dart-define=ENABLE_LOCAL_SUBMISSION_PREVIEW=true
```
See city-cutover.md and production-city-inventory.md for checks. Do not use production credentials in emulator sessions.

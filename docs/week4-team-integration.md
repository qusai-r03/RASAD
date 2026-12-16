# RASAD - Week 4 Team Integration

## Integration information

- Date: 2026-12-16
- Integration branch: qusai
- Integration coordinator: Qusai (Member 3)
- Scope: Week 4 only
- Environment: Firebase Emulator and Chrome
- Firebase project: demo-rasd

## Integrated work

### Member 1 - Ghazal
- Correction request interfaces.
- Citizen correction request submission.
- Optional correction evidence upload.
- Employee correction request review interfaces.

### Member 2 - Zahee
- Secure employee review and editing APIs.
- Employee authorization and city isolation.
- Correction decision and reopening APIs.
- Trusted geographic validation.
- Report image upload hardening.
- Government collection protection.

### Member 3 - Qusai
- Employee report details and classification comparison.
- Integration of employee operations with backend APIs.
- Official location correction application.
- Original GPS and classification preservation.
- Atomic location audit events.
- Integration testing and runtime UI fixes.

### Member 4 - Mohammad
- Integration verification of complaint lifecycle operations.
- Resolution and citizen confirmation.
- Correction decision workflow compatibility.
- Audit history and timeline compatibility.

## Integration changes

- Separate citizen-selected, AI-predicted and official categories.
- Preserve original complaint data.
- Secure employee review, priority, category and status operations.
- Support correction decisions and eligible complaint reopening.
- Apply geographically validated official GPS corrections.
- Preserve original GPS and prevent cross-city reassignment.
- Record official changes in audit history.
- Introduce backend-only Firestore security rules.
- Protect government collections from client access.
- Provide temporary local correction evidence storage.
- Prevent PageStorage collisions in report details.
- Fix profile ListTile Material assertions.
- Avoid requests for missing optional image assets.
- Hide location correction form after official application.

## Verification results

- Flutter analyze: no issues in the last explicitly captured run.
- Flutter regression: 285 tests in the previously recorded full run.
- Final regression command sequence completed successfully.
- Python report backend: 263 tests passed.
- Week 4 backend-only security: 78 checks passed.
- Unified security regression: 5 suites, 190 expected checks.
- Chrome integration: 12 of 13 tracked scenarios passed.
- Correction evidence display: deferred.

## Verified local workflows

1. Citizen login and complaint submission.
2. Original report image upload and retrieval.
3. Employee review and approval.
4. Classification separation.
5. Official category correction.
6. Priority editing.
7. Employee audit history.
8. Complaint resolution.
9. Citizen confirmation.
10. Correction request decision and reopening.
11. Trusted geographic validation and official GPS application.
12. Cross-city report isolation.

## Local startup

Terminal 1:

    firebase emulators:start --config firebase.week4.emulator.json --project demo-rasd --only auth,firestore

Terminal 2, for a fresh emulator environment:

    node tests/firestore/seed-city-preview.cjs

Terminal 3, PowerShell:

    $env:FIREBASE_AUTH_EMULATOR_HOST="127.0.0.1:9099"
    $env:FIRESTORE_EMULATOR_HOST="127.0.0.1:8080"
    $env:GCLOUD_PROJECT="demo-rasd"
    .\backend\.venv-integration\Scripts\python.exe -m uvicorn backend.integration_preview:app --host 127.0.0.1 --port 8000

Terminal 4:

    flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_ARCHITECTURE=true --dart-define=ENABLE_REAL_SUBMISSION=true --dart-define=ENABLE_EMPLOYEE_OPERATIONS_API=true --dart-define=ENABLE_CORRECTION_IMAGE_API=true

## Regression commands

    flutter analyze
    flutter test

    python -m unittest discover -s backend/reports -p "test_*.py" -v

    firebase emulators:exec --config firebase.week4.emulator.json --project demo-rasd --only firestore "node tests/firestore/week4.backend-only.rules.test.cjs"

    firebase emulators:exec --config firebase.city.unified.emulator.json --project demo-rasd --only firestore "node tests/firestore/run-unified-regression.cjs"

## Known limitations and deferred work

- Correction evidence metadata is successfully persisted.
- Correction evidence display in the employee interface remains unresolved.
- Signed evidence retrieval has not been verified end-to-end.
- Original report images must never be replaced by correction evidence.
- Geographic validation uses synthetic boundaries in local integration.
- Local image storage simulates the production storage contract.
- Production Cloudinary and LocationIQ integration was not verified in this run.
- Real AI classification is outside this integration scope.
- Official location application supports one correction per report.
- Backend-only security rules are isolated in a separate emulator configuration.
- Production rules and deployment configuration remain unchanged.
- Production readiness is not claimed.

## Deployment restrictions

No production Firebase deployment was performed.
No production database migration was performed.
The integration is prepared on qusai only.
A separate reviewed production cutover is required.

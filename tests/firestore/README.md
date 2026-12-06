# Firestore rules tests

The rules test suite uses the Firestore Emulator at `127.0.0.1:8080`.

1. From the repository root, start the emulator:

   ```powershell
   firebase emulators:start --only firestore --project demo-rasd
   ```

2. In another terminal, run the tests:

   ```powershell
   Set-Location tests\firestore
   npm test
   ```

The suite covers employee report access by `cityId`, inactive employees and
missing city assignments, approved status transitions and server timestamps,
employee-only notes, and one-time citizen confirmation. Reopening and repeat
confirmation in a later resolution cycle are pending the finalized correction
request and Audit contract.

## Latest run

- Firestore Emulator 1.22.0, Node.js 24.12.0, Firebase SDK 13.2.0
- 4 tests passed, 0 failed (2026-12-06)
- Reopening and per-cycle reconfirmation were not exercised because their
  correction-request and Audit storage contract is still pending.
- Targeted `flutter analyze` for the report model, service and details screen:
  no issues found.
- Full `flutter analyze` reports four existing info-level
  `unnecessary_underscores` notices in `lib/shared/widgets/app_image.dart`
  and `lib/shared/widgets/widgets.dart`; no errors or warnings.

## Week 4 integrated emulator preview

Install the fixtures' dependencies with `npm ci --prefix tests/firestore`.
From the repository root, run:

```powershell
firebase emulators:exec --config firebase.city.unified.emulator.json --project demo-rasd --only firestore "node tests/firestore/city.corrections.rules.test.cjs"
```

The correction suite clears synthetic emulator data. It exercises an accepted
status correction, verifies that the old resolution and confirmation dates
remain in the decision audit, and tests resolution and confirmation of the
next cycle.

For the browser preview, start the isolated emulators and seed demo data:

```powershell
firebase emulators:start --config firebase.city.unified.emulator.json --project demo-rasd --only auth,firestore
```

In a second terminal:

```powershell
node tests/firestore/seed-city-preview.cjs
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CORRECTION_DECISIONS_PREVIEW=true
```

Use demo employee `9000000001` and citizen `9000000003` for
`DEMO-AMMAN-A`, both with password `LocalDemo123!`. Start and resolve the
report as the employee, confirm and submit an incorrect-status request as
the citizen, then accept and reopen the request as the employee. Resolve it
again and confirm the new cycle. The employee audit panel includes the
correction decision and the previous resolution dates.

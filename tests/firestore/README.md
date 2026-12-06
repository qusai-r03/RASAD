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

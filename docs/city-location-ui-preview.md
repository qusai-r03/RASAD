# Location proposal UI preview

Use only the demo emulator. Stop other emulators and run:
```powershell
firebase emulators:start --config firebase.city.location.emulator.json --project demo-rasd --only auth,firestore
```
In a second terminal: node tests/firestore/seed-city-preview.cjs
In a third terminal:
```powershell
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_REPORTS_PREVIEW=true --dart-define=ENABLE_CITY_OPERATIONS_PREVIEW=true --dart-define=ENABLE_ATOMIC_REVIEW_PREVIEW=true --dart-define=ENABLE_ATOMIC_EDITS_PREVIEW=true --dart-define=ENABLE_LOCATION_PROPOSALS_PREVIEW=true
```
Login 9000000001 / LocalDemo123!; open DEMO-AMMAN-A, approve it first, then submit changed coordinates and a reason. Check pending success message, original GPS unchanged, locationProposals subcollection in emulator UI. Refresh and check the proposal still exists in emulator UI; this screen does not list saved proposals yet. Pending/rejected reports cannot submit in saved mode. Local-only Week 4 preview remains unchanged. No geographic application, final audit, or production deployment. Do not run clearing test suites while manual emulator session is active.

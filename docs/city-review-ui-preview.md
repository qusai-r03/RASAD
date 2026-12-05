# Atomic review UI preview

Stop previous emulators. Start the isolated review configuration:
```powershell
firebase emulators:start --config firebase.city.review.emulator.json --project demo-rasd --only auth,firestore
```
In a second terminal, seed the synthetic accounts with node tests/firestore/seed-city-preview.cjs.
In a third terminal:
```powershell
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_REPORTS_PREVIEW=true --dart-define=ENABLE_CITY_OPERATIONS_PREVIEW=true --dart-define=ENABLE_ATOMIC_REVIEW_PREVIEW=true
```
Login 9000000001 / LocalDemo123! and open Reports. Approve DEMO-AMMAN-A with valid category/priority; reject DEMO-AMMAN-B with reason. Refresh and verify terminal decisions and matching auditHistory/initial-review in emulator UI. Try re-review; controls disabled. Check citizen views, cross-city access, and original GPS. Local Week 4 preview remains available without atomic flag; location correction is not persisted. Report review metadata is readable by users allowed to read the parent document, including its citizen owner; hiding reviewer UID in citizen UI is not field-level security. Confirm final privacy policy with team before deployment. Do not run rule tests concurrently with manual preview; they clear emulator data. Other edits still lack atomic audit and the candidate is not production-ready.

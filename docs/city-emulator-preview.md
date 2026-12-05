# Local city reports preview

Only use the demo project. Stop other Firebase emulators first. From repository root, open three PowerShell terminals.

Terminal 1:
```powershell
firebase emulators:start --config firebase.city.emulator.json --project demo-rasd --only auth,firestore
```

Terminal 2:
```powershell
node tests/firestore/seed-city-preview.cjs
```

Terminal 3:
```powershell
flutter run -d chrome --dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_REPORTS_PREVIEW=true
```

Use synthetic National IDs 9000000001 (Amman employee), 9000000002 (Irbid employee), 9000000003 and 9000000004 (citizens). Password for all is LocalDemo123!. These are local-only fictional accounts. AuthService on this branch currently expects National ID; do not change authentication as part of this test.

Expected Reports screen (All filter): Amman 3 reports including one without area; Irbid 1; citizen 9000000003 3 including unassigned; citizen 9000000004 2. Log out between users. Open each report and check geography. The old employee dashboard still uses municipality queries and may show an error under candidate rules; navigate to Reports if possible. The candidate does not enable direct review/status changes. Seed fixtures are synthetic and not a geographic dataset. Do not run rule suites concurrently with manual preview because they clear emulator data. Stop the emulators after the test.

Normal app configuration remains unchanged. The city preview uses the demo project ID and local Auth/Firestore endpoints only; this is not a production deployment or an integrated dashboard test.

# Isolated backend integration

This dedicated app uses the real Firebase Admin ID-token verification against Auth Emulator, real Firestore Emulator writes, the existing report route, synthetic GeoJSON polygons and temporary local image storage. No external LocationIQ or Cloudinary call is made. The emulated token is not a production-signed Firebase token. Production main.py and rules remain unchanged.

PowerShell, from repository root:
```powershell
$env:FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099'
$env:FIRESTORE_EMULATOR_HOST='127.0.0.1:8080'
$env:GCLOUD_PROJECT='demo-rasd'
.\backend\.venv-integration\Scripts\python.exe -m uvicorn backend.integration_preview:app --host 127.0.0.1 --port 8000
```

Start the unified Auth/Firestore emulators and seed demo accounts first. Then run node tests/firestore/backend-city-e2e.cjs from the repository root. It creates one synthetic report per successful run and leaves it available for manual employee review. Images disappear when the local backend stops. Do not reseed an existing manual session unless deliberately resetting it.

The frontend submission UI is not present in either inspected branch; this checkpoint tests the API directly using real emulator sessions, not a Flutter submission screen. Production cloud integration and trusted location application remain separate.

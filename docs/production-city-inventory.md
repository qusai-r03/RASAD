# Production city data inventory

Run only with authorized read-only Firestore access (e.g. IAM Cloud Datastore Viewer) to rasd-5896e. The script uses ADC already available locally, projects only required fields, performs document reads, and prints aggregate counts without UIDs, names, descriptions, coordinates or credentials. Reads may incur Firestore charges. It does not deploy, migrate, or modify records. Do not upload credentials or raw records.

From repository root:
```powershell
.\backend\.venv-integration\Scripts\python.exe -m unittest backend.test_city_data_audit
.\backend\.venv-integration\Scripts\python.exe -m backend.city_data_audit --project rasd-5896e --read-only
```
Use a terminal without emulator variables. If ADC is unavailable or access denied, ask the project owner for a read-only inventory rather than copying service account keys. Registry comparison uses Zahee's twelve LocationIQ city IDs; verified additional polygon-only cities may need separate team review. This is an inventory, not a proof of geographic accuracy or a consistent transactional snapshot. Missing fields and legacy review/status inconsistencies need team decisions before migration. Unknown areas are allowed. No automatic municipalityId conversion.

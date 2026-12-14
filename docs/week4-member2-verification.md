# RASAD - Week 4 Member 2 Verification Report

**Member:** Zahee  
**Role:** Database, Authentication, Backend and Security  
**Branch:** zahee  
**Implementation baseline:** d71159a  
**Verification period:** December 2026

## 1. Executive summary

The Week 4 backend implementation completed its scoped automated
regression with ten successful regression groups and zero failed
groups.

The verification covered trusted employee operations, complaint
editing, correction submission and decisions, geographic validation,
image security, authorization, atomic transactions and concurrent
database operations.

## 2. Implementation commit history

| Commit | Contribution |
|---|---|
| 3cd9071 | Employee authorization, initial review and correction image backend |
| c07fba8 | Correction image security and audit regression |
| 2e0edfd | Official category, priority and status editing |
| deb9abe | Correction decisions and eligible reopening |
| ce6bcbc | Trusted geographic correction validation |
| 623cd31 | Government database security rules and tests |
| d71159a | Report image validation and credential protection |

## 3. Final regression results

| Group | Result |
|---|---|
| Backend unit and API tests | 248 passed |
| Employee review rules | Passed |
| Official editing rules | Passed |
| Location proposal rules | Passed |
| Correction request rules | Passed |
| Dashboard unified rules | Passed |
| Correction image security rules | 35 passed |
| Employee editing integration | 102 checks passed |
| Correction decision integration | 32 tests passed |
| Geographic validation integration | 35 tests passed |

Backend test modules executed: 11.

Regression groups executed: 10.

Successful regression groups: 10.

Failed regression groups: 0.

Final script exit code: 0.

The five original unified Firestore suites have 190 expected checks
according to the repository runner. Their individual executed counts
were not printed in the consolidated regression summary.

The older standalone legacy and candidate-only rule suites were
outside the integrated regression scope.

## 4. Government security verification

| Ruleset | Passed | Failed |
|---|---:|---:|
| Emulator copy of existing deployed government rules | 76 | 0 |
| New dedicated government rules | 76 | 0 |
| Total | 152 | 0 |

Tested identities:

- Unauthenticated client.
- Citizen.
- Employee.
- Firebase client with administrative custom claims.

Tested operations:

- Direct document reads.
- Collection queries.
- National ID queries.
- Document creation.
- Document updates.
- Document deletion.
- Nested document access.
- Unknown collection access.
- Batched modifications.

All tested client operations were denied.

Government identity records were not accessed during the security
rules audit. Synthetic emulator records were used.

Admin SDK permissions remain governed separately by IAM.

## 5. Real Cloudinary verification

An actual Cloudinary account was used with temporary test assets.

Verified operations:

- Image validation.
- Authenticated image upload.
- Authenticated asset metadata.
- Successful signed retrieval.
- Unsigned image access denial.
- Short-lived signed URL access before expiration.
- Expired signed URL denial.
- Fresh signed URL retrieval.
- Successful deletion acknowledgment.
- Independent confirmation that the temporary asset was removed.

Observed HTTP results:

| Operation | HTTP status |
|---|---:|
| Valid signed URL | 200 |
| Unsigned access | 401 |
| Short-lived URL before expiration | 200 |
| Same URL after expiration | 401 |
| Fresh signed URL | 200 |

## 6. Correction image integration

The FastAPI correction endpoints were tested using:

- Firebase Authentication Emulator.
- Firestore Emulator.
- Real Cloudinary storage.
- FastAPI TestClient.

The integration completed successfully.

Coverage included ownership checks, optional evidence submission,
image metadata persistence, authorized image retrieval, cross-city
denial and temporary test-data cleanup.

The separate Firestore rules regression confirmed continued
compatibility of image metadata with correction acceptance,
rejection and eligible reopening.

## 7. Real geographic service verification

The correction validation backend was verified using the real
LocationIQ service with isolated Firebase emulator records.

| Coordinates | Expected assignment | Expected operation |
|---|---|---|
| 31.9539, 35.9106 | Amman | Same-city validation |
| 32.5556, 35.8500 | Irbid | Transfer review required |

The verification script completed its required success checks before
publishing the geographic implementation commit.

The original complaint location and city assignment remained
protected.

Automatic geographic application and cross-city reassignment remain
disabled.

## 8. Transaction and concurrency verification

### Official editing

- Concurrent independent edits maintained both changes.
- Two successful edits created two audit records.
- Consecutive audit states remained consistent.
- The final audit matched the resulting complaint.
- Duplicate simultaneous work-start operations produced one success
  and one conflict.

### Correction decisions

Concurrent acceptance and rejection produced:

```text
[200, 409]
```

Concurrent identical decisions produced:

```text
[200, 409]
```

Exactly one decision and one corresponding audit were committed.

### Geographic validation

Concurrent validation produced:

```text
[200, 409]
```

Exactly one trusted validation record was committed.

### Rollback behavior

Deliberately conflicting transactions were used to verify rollback.

Tests confirmed that failed writes did not leave partial complaint
changes, orphan audit documents or incomplete validation records.

These results describe emulator behavior. Production concurrency
and load characteristics require separate operational verification.

## 9. Credential and repository audit

Initial repository security audit:

- Tracked files inspected by filename: 329.
- Text files scanned: 288.
- Flutter backend credential references detected: 0.
- Matching sensitive historical filenames: 0.
- Initial potential credential findings: 1.
- Confirmed synthetic emulator credential: 1.
- Unresolved findings under the implemented scan patterns: 0.
- Initial missing ignore protections: 13.

After repository hardening, all 23 selected ignore checks passed.

The audit used targeted patterns and historical filename inspection.
It does not establish that every historical file version or every
possible credential format is free of secrets.

## 10. Upload security

The original complaint upload endpoint was strengthened to include:

- Firebase revoked-token checking.
- Active citizen validation.
- Actual image content decoding.
- MIME and detected file format consistency.
- Maximum 5 MiB upload size.
- Maximum 20 million decoded pixels.
- Animated image rejection.
- Empty, invalid and corrupted image rejection.

Existing report creation and geographic integration regression
tests passed following these changes.

Original report delivery still uses the existing imageUrl contract.
A separate authenticated storage migration remains outstanding.

## 11. Reproducing backend tests

From the repository root, using the existing Python virtual
environment:

```powershell
.\backend\.venv\Scripts\python.exe -m unittest `
    backend.reports.test_correction_backend `
    backend.reports.test_correction_decisions `
    backend.reports.test_employee_authorization `
    backend.reports.test_employee_edits `
    backend.reports.test_employee_review `
    backend.reports.test_employee_routes `
    backend.reports.test_geographic_integration `
    backend.reports.test_location_validation `
    backend.reports.test_report_upload_security `
    backend.reports.test_routes `
    backend.geography.test_service
```

## 12. Reproducing emulator integration

Use a dedicated demo project and isolated emulator processes.

The following commands assume the configured local ports are free.

```powershell
firebase emulators:exec --only "auth,firestore" --project demo-rasd ".\backend\.venv\Scripts\python.exe -m backend.reports.employee_edits_emulator"
```

```powershell
firebase emulators:exec --only "auth,firestore" --project demo-rasd ".\backend\.venv\Scripts\python.exe -m backend.reports.correction_decisions_emulator"
```

```powershell
firebase emulators:exec --only "auth,firestore" --project demo-rasd ".\backend\.venv\Scripts\python.exe -m backend.reports.location_validation_emulator"
```

The geographic emulator suite simulates LocationIQ responses.
It requires no live LocationIQ API credits.

## 13. Reproducing integrated Firestore rules tests

With the configured Firestore emulator port 8080 available:

```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/run-unified-regression.cjs"
```

```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.correction-images.rules.test.cjs"
```

The final consolidated regression additionally used temporary
test copies to support dynamically allocated emulator ports.

The government rules suite is located at:

```text
tests/firestore/government.rules.test.cjs
```

The government suite requires RASD_GOV_DEPLOYED_RULES to point to
a retrieved copy of the active government Firestore rules when
performing the complete deployed-versus-candidate comparison.

Never point emulator test commands at production services.

## 14. Verification limitations

The following activities remain outside the completed automated
backend regression:

- Full Flutter Web integration of every new endpoint.
- Production deployment.
- Production load and concurrency testing.
- Dedicated runtime IAM identity verification.
- Migration of original complaint images to authenticated delivery.
- Official administrative area boundary approval.
- Automatic cross-city complaint transfers.
- Complete migration away from existing direct Flutter writes.

No production Security Rules or IAM permissions were changed during
these verification activities.

## 15. Integration readiness

The implemented Week 4 backend operations are ready for coordinated
team integration and further frontend verification.

The integration team should use the accompanying API guide:

```text
docs/week4-member2-backend.md
```

Production release remains subject to team review, configuration,
security approval and end-to-end acceptance testing.

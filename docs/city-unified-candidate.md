# Unified city candidate — correction contract

Emulator only. Extends the tested location candidate with a provisional citizen correction request subcollection and atomic employee decision. Acceptance of category/location requests records a decision only, not the actual change. Reopening requires an accepted stored incorrect_status request on an approved resolved report. Current resolvedAt and citizenConfirmedAt are cleared; old values are retained in immutable request audit. workStartedAt stays unchanged. Subsequent resolution can use the existing atomic edits operation. No geographic assignment or trusted backend deployment.

Paths: reports/{reportId}/correctionRequests/{autoId}, and nested audit/decision. The decision audit is separate from report auditHistory; team must agree on unified history reads. Request owner can read their request including decision metadata; internal audit only same-city employees. Proposed reason vocabulary and max 500 characters must be agreed. No UI wiring or citizen submit service yet. Do not replace existing team schema blindly.

Geographic application contract: trusted server reads pending location proposal and report, rechecks actor account/city and original/current location plus version, resolves GPS using approved versioned dataset, rejects unknown/cross-city without separate transfer authorization, then writes officialLatitude/officialLongitude, verified area fields, proposal result and immutable audit atomically. Never write original GPS. Client rules intentionally deny all application writes. Backend implementation requires Member 2 resolver and team transfer policy.

Run correction suite in isolated emulator:
```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.corrections.rules.test.cjs"
```
Unified candidate is not release-ready until all regression tests run against it and team integration is complete. Prior candidate files and production config unchanged.

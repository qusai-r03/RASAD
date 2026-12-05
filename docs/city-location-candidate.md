# Location correction proposal candidate

This is an isolated successor to the atomic edits candidate. No production deployment or trusted geographic service is assumed. The employee can submit a pending immutable proposal for an approved report in their city. The proposal records original and proposed coordinates, reason, actor, city and server time. It does not change original GPS, official GPS, city or area. Internal proposal visibility is provisional (active same-city employees only). Reason limit provisionally 500 characters. ReportService.proposeLocationCorrection is emulator-only and additionally requires ENABLE_LOCATION_PROPOSALS_PREVIEW. No UI wiring yet.

A trusted backend must re-read the report and proposal, validate active actor and current assignment, resolve the proposed GPS using Member 2's approved dataset, reject stale/unknown/cross-city changes unless separately authorized, and atomically write official coordinates, verified city/area, proposal decision and audit event. Do not treat this proposal as approved or as a geographic assignment. The final schema and transfer policy need team agreement. Repeated proposals are allowed; final application must handle competing proposals and stale versions.

Run:
```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.location.rules.test.cjs"
```

# City operations candidate (Member 3 integration proposal)

Separate from firestore.city.candidate.rules and the active production configuration. Run only in demo-rasd. The original 51-case suite deliberately denies direct status writes and remains unchanged. This second candidate permits approved same-city status transitions with server timestamps, citizen owner confirmation once after resolution, and internal employee notes (same-city active employees only, append-only). Citizen-visible history is not the same as internal notes. Confirm visibility with Member 4.

ReportService now exposes Member 4's four operation signatures and EmployeeNote. Calls require all three emulator/preview flags and demo-rasd project ID. These flags are not security controls; rules enforce authorization. No UI activation in this commit. The operation candidate is not final audit-enforced Week 4 backend: priority/category/status writes are not yet atomically paired with immutable audit events. Do not deploy. Review approval remains denied; use approved fixtures for tests. Reopening remains excluded. Legacy noncanonical statuses and missing start/resolution timestamps require migration before advancing.

Run:
```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.operations.rules.test.cjs"
```

Keep manual preview and rule tests separate because tests clear demo data. Final integration must align notes visibility, transition rules and history schema with Members 2 and 4.

# Atomic edits candidate
Separate emulator-only successor to city review candidate. Initial review remains unchanged. Post-review priority/category changes require approved review; normal status and citizen confirmation must write a new immutable audit event in the same transaction. Each operation links a fresh Firestore auto-ID through lastAuditId. Direct unaudited changes are denied by these candidate rules. Internal notes remain append-only, not a separate audit event. Existing candidates and production rules are unchanged.

ReportService preserves public signatures. ENABLE_ATOMIC_EDITS_PREVIEW=true selects audited writes and requires the existing city emulator/operations flags and demo-rasd. No UI change in this commit; use only with the matching rules. Approved-only editing is a proposed policy; pending review selects category/priority through initial review. Audit snapshots are internal; team must agree on citizen-visible history and reviewer privacy. No trusted server endpoint or final deployment yet.

Test:
```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.edits.rules.test.cjs"
```

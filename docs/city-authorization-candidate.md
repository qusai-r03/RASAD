# City authorization candidate — Member 3

This is an isolated emulator candidate, not the active firestore.rules. It must not be deployed as-is. It preserves citizen ownership reads and city-scoped employee reads, permits same-city single-field priority/category updates, and denies direct reviewStatus changes until a trusted atomic review operation and audit contract are integrated. Member 4 status/notes/confirmation rules remain to be integrated. The candidate assumes lowercase ASCII city identifiers with optional underscore/hyphen separators; Member 2 must confirm this convention before cutover. No municipality fallback is allowed.

Run only against the demo emulator:
```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.rules.test.cjs"
```

The legacy rules and existing 56-case suite are unchanged. Do not point production at this candidate. New rules tests require local execution. After testing the isolated candidate, coordinate with Members 2 and 4, complete data migration and trusted writes, and then test the unified rules and Flutter clients together.

Statistics policy agreed with Member 1: all city reports contribute to total and area totals; operational pending/in-progress/resolved count approved reports only; awaiting-review and rejected are separate; missing or legacy pending review status is awaiting review unless migration establishes a verified decision. Approved category charts use approvedStatisticsCategory only; no AI/citizen fallback.

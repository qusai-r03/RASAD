# Atomic initial review candidate

Emulator-only proposal, not a trusted server endpoint or production rules. The report update and fixed auditHistory/initial-review event must be committed together; rules independently validate actor, city, current state, before/after values and server timestamp on both writes. The fixed event ID prevents duplicate initial decisions. Audit is immutable to clients. A trusted backend and final audit schema still need team agreement. Internal audit reads are same-city active employees only; citizen-visible history is a separate contract. Rejection reason limit is provisionally 500 characters.

ReportService.reviewComplaint is gated by USE_FIREBASE_EMULATORS, ENABLE_CITY_REPORTS_PREVIEW, ENABLE_CITY_OPERATIONS_PREVIEW and ENABLE_ATOMIC_REVIEW_PREVIEW, plus demo project identity. It is not wired into UI. The older updateReviewStatus path is denied by the candidate. This candidate still allows earlier direct priority/category/status operations without audit; do not deploy until those paths are hardened and the final unified rules are tested. Correction and reopening remain out of scope.

Run only against stopped/isolated demo emulator:
```powershell
firebase emulators:exec --only firestore --project demo-rasd "node tests/firestore/city.review.rules.test.cjs"
```

# Coordinated city cutover

The tested unified candidate is promoted to firestore.rules (authorization logic unchanged). Previous rules are retained in firestore.legacy.rules for review/rollback planning. The unified emulator config and all five regression suites now exercise firestore.rules. No production deployment or migration has occurred.

Use one ENABLE_CITY_ARCHITECTURE=true flag instead of the individual city and atomic preview flags. For the isolated Chrome test combine USE_FIREBASE_EMULATORS=true and ENABLE_LOCAL_SUBMISSION_PREVIEW=true. Existing preview flags remain compatible. The new flag without emulators opts into city operation clients against rasd-5896e only; do not use against production before team-approved cutover. The other platform Firebase project configurations must be reconciled before release. Legacy builds must not be used against the new rules. No legacy municipality fallback occurs in city mode.

Release blockers: verify existing employee cityId and report cityId coverage with trusted read-only inventory, reconcile SRS category/area policy, genuine production token and external services integration, real photo/GPS submission (local preview remains synthetic), Android setup, and coordinated deployment. Location proposals remain proposals, not trusted geographic reassignment. No production data has been inspected or changed by this commit.

Local regression: firebase emulators:exec --config firebase.city.unified.emulator.json --only firestore --project demo-rasd "node tests/firestore/run-unified-regression.cjs"

Never deploy rules merely because the file is named firestore.rules. Team must coordinate a cutover and rollback plan first.

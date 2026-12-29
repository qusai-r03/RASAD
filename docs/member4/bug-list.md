# Member 4 — integration bug list

| ID | Observation | Status | Verification |
| --- | --- | --- | --- |
| M4-01 | Citizen route shortcut test looked for a removed FilledButton after the dashboard redesign. | Fixed test finder | Targeted dashboard tests passed |
| M4-02 | Employee statistics expansion used a decorated container that hid ListTile ink effects. | Fixed with Material | Both 320px and 1365px tests passed |
| M4-03 | Real Android notification delivery has no device evidence yet. | Open acceptance item | Only desktop and browser Flutter devices are available |
| M4-04 | Independent live Gemini pilot has no approved labeled image set or recorded results. | Open acceptance item | No live request or accuracy claim |
| M4-05 | FID registration, update, and removal have no authenticated backend endpoint or persistence schema. | Blocked on backend contract | Client UID must come from verified Firebase identity; no parallel client store added |
| M4-06 | Notification preferences have no agreed categories, storage API, or delivery enforcement. | Blocked on backend/UI agreement | Profile entry remains a placeholder |
| M4-07 | Payload type names and shared fields are handled by Flutter but not approved as a cross-team contract. | Integration pending | Client currently validates `type` and `reportId`; see `notification-contract.md` |

See `week5-8-local-verification.md` for exact current test results and
`notification-contract.md` for the FID, preferences, and payload blockers.

# Member 4 — integration bug list

| ID | Observation | Status | Verification |
| --- | --- | --- | --- |
| M4-01 | Citizen route shortcut test looked for a removed FilledButton after the dashboard redesign. | Fixed test finder | Targeted dashboard tests passed |
| M4-02 | Employee statistics expansion used a decorated container that hid ListTile ink effects. | Fixed with Material | Both 320px and 1365px tests passed |
| M4-03 | Real Android notification delivery has no device evidence yet. | Open acceptance item | Android SDK unavailable in this environment |
| M4-04 | Independent live Gemini pilot has no approved labeled image set or recorded results. | Open acceptance item | No accuracy claimed |

The full Flutter suite passed 796 tests after M4-01 and M4-02 were addressed.
See `week5-8-local-verification.md` for the remaining joint acceptance work.

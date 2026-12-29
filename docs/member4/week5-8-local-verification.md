# Member 4 — local verification (2026-12-29)

## Branch and working-tree scope

- Branch: `RASAD-mohammad-week7-8`; baseline commit before this update:
  `65be4b4`. The FCM foundation is in `0429638`.
- Six Linux/Windows generated plugin registrant files appear modified in
  `git status`, but have no content diff. They were left untouched and excluded
  from the commit.
- `git diff --check` reported no whitespace errors. Git printed its usual
  LF-to-CRLF conversion notices for Windows working-tree files.

## Flutter

| Check | Result |
| --- | --- |
| `flutter analyze` | Passed; no issues found |
| `flutter test` | 797 passed, 0 failed |
| `flutter test test/notification_destination_test.dart` | 6 passed, 0 failed |

The focused route tests cover accepted destinations, encoded report IDs,
invalid/missing payload values, unknown notification types, and ignoring
unapproved destination/additional-data fields.

## Backend AI tests

The declared `Pillow` dependency was missing from the default Python
environment. The required AI test dependencies, including the pinned
`google-genai==3.10.0` and `cloudinary==1.47.0`, were installed in a temporary
Python 3.12 virtual environment. No project dependency manifest was changed.

| Test modules | Result |
| --- | --- |
| `backend.ai.test_ai_service` | Passed |
| `backend.ai.test_ai_routes` | Passed |
| `backend.ai.test_evaluation` | Passed |
| `backend.ai.test_evaluation_report` | Passed |
| Combined run | 48 passed, 0 failed |

These are offline tests using mocked provider calls. `GEMINI_API_KEY` was
absent and `RASD_ENABLE_HOSTED_AI` was unset; no live Gemini request was made.
There is no approved labeled image set or recorded live output, so no
classification metrics or comparison with the evaluation report are claimed.

## Android and FCM

- `android/app/google-services.json` exists and contains a client matching the
  Android `applicationId`.
- The manifest declares `POST_NOTIFICATIONS`, disables FCM auto-init, and
  enables Firebase Installation ID support.
- No Android SDK environment variable, `adb`, Android device, or emulator was
  available. Flutter listed only desktop/browser devices. Permission prompts,
  FID registration, delivery, and foreground/background/terminated tap flows
  were not physically tested.

## FID, preferences, and integration status

- No authenticated FID registration/update/removal endpoint or backend
  persistence schema exists in this branch. No FID lifecycle backend tests can
  run until that contract is provided.
- No notification-preferences API, storage model, confirmed category list, or
  delivery enforcement exists. No preference API tests can run yet.
- Flutter's observed payload behavior and the owner decisions needed for FID,
  preferences, and shared payload integration are documented in
  `notification-contract.md`.

## Gemini pilot runbook

After obtaining an approved, privacy-cleared image set, owner approval, and
provider key/quota, record results with the existing evaluator:

```sh
python -m backend.ai.evaluation_report --results backend/private/ai-evaluation/results.jsonl --output backend/private/ai-evaluation/report
```

The reporter makes no network requests and writes `report.md` and
`confusion-matrix.svg`. Review results and exclusions before sharing; do not
commit images, FIDs, tokens, API keys, or prediction IDs.

## Acceptance still required

- Backend/UI owners approve FID lifecycle and preferences contracts, including
  account binding, multiple devices, logout/account deletion, supported types,
  and delivery enforcement.
- Backend/UI owners approve payload names and role-appropriate destinations.
- Run foreground/background/terminated delivery, permission, registration,
  account lifecycle, and navigation checks on a real Android device.
- Run the approved live Gemini pilot and publish only metrics from recorded
  results.

# Member 4 — local verification

## Completed in this working tree

- Notification destinations for `report_update` and `nearby_alert` are
  independently testable and used by the app's message handler.
- The existing startup handler queues navigation until session restoration.
- The offline evaluation reporter generates a Markdown report and SVG
  confusion matrix from the existing recorder's JSONL output.
- Fixed the employee dashboard's Material/ListTile painting warning and
  updated the citizen route shortcut test to match the redesigned control.

## Verification

| Check | Result |
| --- | --- |
| Flutter full suite, city architecture and route check enabled | 796 passed |
| Flutter analyze | No issues found |
| Notification destination and shared map tests | 13 passed |
| Python report tests | 5 passed |
| Full Python evaluation tests | Blocked because `Pillow` is not installed |
| Android debug build | Blocked because Flutter could not locate the Android SDK |
| Live Gemini evaluation | Not run |
| Real Android notification delivery | Not run |

The first full Flutter run had three failures. The dashboard painting issue
and outdated shortcut finder were corrected before the successful 796-test run.
Flutter output is in the local workspace's `flutter-full-test.log`.
Python dependencies could not be installed from the configured package index.
The Android build stopped before compilation because no Android SDK was found.

## Generate the report

After independently labeling the approved pilot images and recording live
results using the existing evaluation recorder, run from the project root:

```sh
python -m backend.ai.evaluation_report --results backend/private/ai-evaluation/results.jsonl --output backend/private/ai-evaluation/report
```

The output is `report.md` and `confusion-matrix.svg`. The reporter does not
make network requests. Review results and exclusions before sharing them.

## Joint acceptance still pending

- Confirm the notification payload and settings contract with Member 2 and
  the notification screens with Member 1.
- Verify actual delivery and navigation in foreground, background and
  terminated states on a physical Android device.
- Collect the independently labeled 20-image pilot and run Gemini within
  the agreed quota. Report actual results and transport failures separately.
- After the team integrates the branches, repeat end-to-end acceptance and
  produce the Android demo build and evidence.

No live accuracy, delivery, or release-readiness claim is made here.

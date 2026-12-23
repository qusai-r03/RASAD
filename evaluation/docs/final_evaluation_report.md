# Final evaluation report

## Current verified status (2026-12-23)

- Run ID: `mock_final_20261223`
- Endpoint and model version: unavailable; no image-classification endpoint
  exists in the checked-in backend.
- Dataset: `dataset/manifest.csv`, 92 validated image rows.
- Real classifier mode: not run. `POST /reports/` creates a report and is not a
  classifier endpoint.
- Mock mode: pipeline smoke test only; it echoes each expected label.

## Real classifier results

| Metric | Value |
| --- | ---: |
| Samples | Not available |
| Accuracy | Not available |
| Macro precision | Not available |
| Macro recall | Not available |
| Macro F1 | Not available |
| Successful API responses | 0 (no requests made) |
| Failed API responses | 0 (no requests made) |
| Mean response time (ms) | Not available |

## Mock pipeline smoke test (not model performance)

The run in [`../results/mock_final_20261223/`](../results/mock_final_20261223/)
processed 92 rows with 92 successful mock responses. The expected-label echo
produced 1.0 accuracy, macro precision, macro recall, and macro F1, with a
0.00325 ms mean local mock-call time. These values measure only the evaluator's
CSV/metric path and must not be interpreted as model quality or API latency.

## Per-class results

Attach `class_metrics.csv` and `confusion_matrix.csv`.

## Interpretation and limitations

Document dataset coverage, source/license constraints, category policy, priority
policy, failure cases, and whether values are real endpoint results or a mock
pipeline smoke test. Never present mock metrics as classifier performance.

## Limitations

No measured classifier performance can be reported until the backend exposes a
real image-classification endpoint and its request/response contract is
confirmed. Complaint `medium` priorities reflect the backend's fixed persisted
value; they are not image-derived ground truth.

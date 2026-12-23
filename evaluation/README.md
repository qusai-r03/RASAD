# Complaint classification evaluation

This self-contained Python tool evaluates a configured image-classification
endpoint. It does not change the Flutter application or submit reports to the
existing report-creation API.

The current app labels the four choices as temporary/mock values:

| Dataset label | Current app choice |
| --- | --- |
| `pothole` | حفرة في الطريق |
| `garbage_accumulation` | نفايات متراكمة |
| `street_lighting` | إنارة شوارع |
| `water_leak` | تسرب مياه |

`unrelated` is a negative/unknown-class test label, not a fifth complaint
category. Dataset labels and image attribution are recorded in
[`dataset/manifest.csv`](dataset/manifest.csv).

The backend exposes `POST /reports/`, which creates an authenticated report and
returns a report ID; it does not return a predicted image category. Do not use
that endpoint for this evaluator. No classifier endpoint is configured in this
repository, so no real classification performance is claimed.

The sourced dataset currently has 20 verified examples per complaint class and
12 unrelated examples. Two unrelated samples retain their original
`street_lighting` folder paths; the manifest labels are authoritative. Sequential
photographs from the same incident may be present; review the caveat in
[`docs/dataset.md`](docs/dataset.md). The checked-in
[`results/mock_final_20261223/`](results/mock_final_20261223/) CSVs are
explicitly synthetic pipeline checks, not classifier performance results.

See [`docs/run_evaluation.md`](docs/run_evaluation.md) for running the tool and
[`docs/dataset.md`](docs/dataset.md) for source and labeling details.

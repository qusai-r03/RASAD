# Test results register

| Run ID | Date (UTC) | Mode | Dataset rows | Passed | Failed | Result files | Notes |
| --- | --- | --- | ---: | ---: | ---: | --- | --- |
| Unit tests | 2026-12-23 | mock HTTP responses | n/a | 9 | 0 | n/a | Includes metric, unrelated, invalid-data, API, and CSV checks. |
| Dataset smoke | 2026-12-23 | mock | 90 | 90 | 0 | [`mock_smoke/`](../results/mock_smoke/) | Synthetic label echo only; 100% metrics are not classifier performance. |
| Final dataset integrity | 2026-12-23 | local validation | 92 | 92 | 0 | n/a | Pillow, source metadata, priority values, tag vocabulary, and SHA-256 checks passed; 2 paths remain in their original folder. |
| Final mock smoke | 2026-12-23 | mock | 92 | 92 | 0 | [`mock_final_20261223/`](../results/mock_final_20261223/) | Synthetic expected-label echo only; 100% metrics are not classifier performance. |

No live evaluation has been run because the repository has no image-classifier
endpoint. Unit-test execution is reported separately from classifier accuracy.
See the final evaluation report template for the distinction.

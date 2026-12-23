# Integration testing checklist

- [x] Inspect the repository: no image-classifier endpoint is implemented or
  configured.
- [ ] Confirm the classifier endpoint and deployed model/version with the
  backend owner before live testing.
- [ ] Confirm request method, multipart image field, authentication, and
  timeout expectations.
- [x] Verify `POST /reports/` is report creation, not image classification; do
  not use it for this evaluation.
- [ ] Confirm response label names match the four app choices and `unrelated`
  rejection behavior.
- [ ] Confirm confidence range and priority policy.
- [ ] Confirm test credentials are short-lived and supplied only via environment
  variables.
- [x] Run unit tests before endpoint testing (9 passed, 0 failed on 2026-12-23).
- [x] Verify dataset source attribution, image integrity, priorities, and exact
  duplicate checks (92 files, 0 duplicates).
- [ ] Run a small real endpoint batch first; review response times and failures.
- [ ] Export real-mode per-image, class metric, confusion matrix, and summary
  CSV files after a classifier endpoint is available. Mock CSVs are archived
  separately and marked `mode=mock`.
- [ ] Run unrelated, dark/unclear, edge-case, and multi-issue examples.
- [ ] Review errors and fill the final report; label all mock results as mock.

# RASAD — Mohammad, Weeks 5–6 evaluation

This clean handoff preserves the standalone evaluator from Mohammad's historical
commit `d5707dd` while keeping the application and backend unchanged. Its API
adapter and labels are aligned with the team's
[Week 5 AI contract](https://github.com/qusai-r03/RASAD/blob/integration/week5-6-backend/docs/week5-ai-team-contract.md).
The team-owned recorder and aggregate metrics in `backend/ai/` remain the
preferred tools for coordinated live evaluation.

## Status

- Original, legacy-taxonomy dataset: 92 images, previously documented integrity
  and 9 passing tests; preserved on the historical branch, not copied here.
- Updated evaluator: 12 local unit tests pass (mock HTTP only); no real AI calls.
- Final taxonomy: `pothole`, `garbage`, `damaged_sidewalk`, `stray_dogs`;
  `unknown` is the negative/ambiguous evaluation label.
- The original street-light and water-leak photos are not positive classes
  under the new taxonomy. Do not silently relabel them.
- Team guidance requires local, privacy-cleared images and private results;
  no images or populated dataset manifest are published in this handoff.
- The GitHub main baseline is Week 4; the /ai/predict implementation belongs to
  the separate integration backend branch. Do not use POST /reports/ for evaluation.

See [dataset plan](docs/dataset.md), [run instructions](docs/run_evaluation.md),
[report template](docs/final_evaluation_report.md) and
[integration checklist](docs/integration_testing_checklist.md).

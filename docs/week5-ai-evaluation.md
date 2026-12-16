# Weeks 5–6 — AI classification evaluation

Status: tooling, not a completed accuracy study. At 2009cc5, all 49 AI unit
tests and 263 Week 4 backend tests passed. The prior live synthetic smoke
test returned pothole at 0.95 subjective confidence in 2.27 s. One result
does not establish accuracy. Member 4 independently labels evaluation cases;
Member 3 provides the endpoint and evaluation tools.

## Dataset

Suggested pilot: 4 distinct images per known class (16 total), plus 4
ambiguous or unrelated images labeled unknown (20 total). This is a small
pilot, not a statistically representative dataset. Do not reuse prompt
development examples as independent evaluation. Avoid near-duplicates as well
as identical files. Record labels before viewing predictions.
Use synthetic or explicitly privacy-cleared images only. No identifiable people,
faces, license plates, addresses, documents or other personal information.
Remove embedded metadata; visible content remains a privacy risk.
Review Gemini terms and confirm free-tier availability before any live calls.
Store images/results under backend/private/ai-evaluation/ (already gitignored).
Do not upload the dataset, raw tokens, prediction IDs or API key to GitHub.

## Record one case

Start the existing demo Firebase emulators and backend.integration_preview
with the explicit Gemini preview settings. Single operator, no parallel CLI
processes. Confirm the label independently first. Then run:

    python -m backend.ai.evaluation_record --live --privacy-cleared --image backend/private/ai-evaluation/pothole-01.png --case-id pothole-01 --expected pothole

Replace the image path, case ID and ground truth for each case. The default
JSONL results file is backend/private/ai-evaluation/results.jsonl.
Optional --expected-severity low|medium|high records an independently reviewed
severity label. Omit when the rubric/label is not yet agreed.
The recorder uses the authenticated local API and original image bytes, never a
direct Gemini call. Each invocation initiates at most one prediction request,
no automatic retries. The backend may retry internally via the SDK. Respect
30 s account cooldown, 3/min, 20/rolling 24 h per process and actual provider
limits. Do not restart the backend to bypass quotas. No billing guarantee.
HTTP errors are recorded as failures. A transport exception without HTTP
response is not recorded; note it separately and do not silently omit it from
the evaluation report. Do not retry a case under a different ID just to
improve accuracy. The recorder rejects exact duplicate image digests and case IDs.
No reports are created. No prediction IDs or tokens are written to the file.

## Offline metrics

    python -m backend.ai.evaluation

Outputs five-label confusion matrix (successful HTTP requests only),
known-class accuracy among successes and across all attempts, separate unknown
detection, per-class precision/recall/F1, macro-F1 for supported known classes,
known-case coverage (non-manual result across all attempts), selective accuracy
among non-manual known results, API success rate/error counts, severity accuracy
where independently labeled, mean and median successful latency.
Unknown predictions on known cases count as misses. Unknown ground truth cases
are excluded from known accuracy but can contribute false positives in precision.
Undefined ratios are null, not zero or 100%. API failures count against the
all-attempt metrics. Do not interpret subjective model confidence as accuracy.
Report dataset sizes and all exclusions. This is classification evaluation,
not a validation of official municipal priority or model calibration.

## Automated tests

    python -m unittest backend.ai.test_evaluation -v

The tests use fabricated response records and make no external requests.
Production integration, durable quota and atomic receipt/report saving remain
pending. No changes to canonical Week 4 categories or production configuration.

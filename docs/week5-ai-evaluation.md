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
no automatic retries. The SDK is configured for one attempt. Respect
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

## Synthetic baseline — 2026-12-17 (Fedora)

Verified by Member 3 on commit 1fffff8: 59 AI tests and 263 report regression
checks passed on Linux; authenticated live preview passed all five checks,
including prediction reference issuance and 600-second lifetime (2.30 s).
Separate five-case synthetic development run, using gemini-3.5-flash-lite:

| Expected | Returned | Subjective confidence | Severity | Latency (s) |
| --- | --- | ---: | --- | ---: |
| pothole | pothole | 0.95 | medium | 1.063 |
| garbage | garbage | 0.90 | medium | 1.422 |
| damaged_sidewalk | unknown | 1.00 | unknown | 2.286 |
| stray_dogs | stray_dogs | 0.95 | low | 2.186 |
| unknown | unknown | 1.00 | unknown | 2.333 |

All five HTTP requests succeeded. Intended known-category accuracy 3/4 (75%),
all five intended labels 4/5 (80%), macro-F1 across known classes 0.75,
known coverage 3/4, selective accuracy 3/3, unknown detection 1/1.
Mean latency 1.858 s; median 2.186 s. Severity labels were absent, so severity
accuracy was not measured. No report was created.

These are schematic development drawings, not an independent photo dataset.
The pothole drawing was reused from the smoke check. The sidewalk drawing
lacks unambiguous pedestrian/roadway context, and the dog drawing cannot
establish ownership or abandonment. The unknown sidewalk result activated
manual selection and suppressed priority, as designed. A confidence of 1.00
on unknown is not certainty about the actual class. Do not report these
small-sample scores as real-world performance or change the prompt solely to
force an answer on an ambiguous drawing.

Keep this baseline separate from Member 4's independently labeled,
privacy-cleared photo evaluation. Freeze the current prompt for that pilot;
inspect errors before proposing revisions. If a revision is made, version the
prompt, preserve the baseline, and evaluate on separate held-out images.
The local registry remains temporary. Member 2 owns the proposed durable
prediction store, atomic report submission, and hosting configuration;
coordinate before changing shared startup files or production behavior.


## Held-out photo plan for the v2 candidate

Keep the original v1 pilot unchanged. Have two reviewers agree on category and
visible severity before running the recorder. Retain unresolved ambiguity as
unknown. Reserve a separate set for v2. Do not tune on either evaluation set.
Record prompt version, model, date and set ID alongside separate private results
files. Avoid mixing v1 and v2 in the default results file.

For a 20-case v2 pilot use four distinct approved photos per known class and
four unknowns (unrelated, ambiguous surface, obscured scene, tied issues).
Include a clear roadway cavity, broken pedestrian slabs, one dominant issue
among several, a dim but legible scene and dogs without visible obstruction.
Use low for minor damage with ample passage, medium for partial obstruction,
high for near-total obstruction or a clear major hazard. Leave severity
ungraded when evidence is insufficient and check suppression manually.

Check the budget before each call and stop on quota or persistent failures.
Use the recorder and metrics above. Report sample counts, misses, abstentions,
per-class measures, false positives on unknowns and failures separately.
Review each high-priority disagreement and any priority assigned without evidence.
Report uncertainty from small samples. Do not infer improvement from different
pilot sets. No live v2 accuracy or cost is claimed here.

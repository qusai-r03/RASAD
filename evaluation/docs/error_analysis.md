# Error analysis

## Status

No real classifier endpoint is implemented or configured in the repository.
There are therefore no measured classifier errors to analyze yet. Do not infer
errors from mock output. The 92-row mock run echoes ground truth and is excluded
from model-error analysis.

## Dataset review findings

- `street_lighting/012.jpg` shows an intact street lamp rather than a clear
  reported fault, so its manifest category is `unrelated`.
- `street_lighting/020.jpg` depicts tornado debris without a clearly identifiable
  street-light fault, so its manifest category is `unrelated`.
- Both files were retained at their original paths after relocation was denied;
  this leaves a known mismatch between those paths and their manifest labels.
- `street_lighting/020.webp` is a visually ambiguous damaged-lamp example and
  is tagged `edge_case`; it shows a detached shade on the ground.
- Complaint priority `medium` is a backend default, not an image-derived label.

## Per-run review table

| Image path | Expected | Predicted | Confidence | Error type | Likely cause | Follow-up |
| --- | --- | --- | ---: | --- | --- | --- |
| — | — | — | — | — | — | Fill from `per_image.csv` after a real run. |

Review misclassifications by category, low-confidence predictions, unrelated
images incorrectly accepted as complaints, connection failures, and invalid
responses. Record the evaluator run ID and preserve the original CSV exports.

# Run the evaluator

From the project root:

    python -m pip install -r evaluation/requirements.txt
    python -m unittest discover -s evaluation/tests -v

Place privacy-reviewed images and the locally completed manifest under
`evaluation/private/dataset/` (gitignored); the manifest's image paths are
relative to its own directory. To check the CSV pipeline offline:

    python evaluation/run_evaluation.py --mock

Mock mode echoes expected labels; its scores are not AI accuracy.

## Coordinated real evaluation (not executed here)

Prefer the backend team's `backend.ai.evaluation_record` and
`backend.ai.evaluation` described in
[their evaluation guide](https://github.com/qusai-r03/RASAD/blob/integration/week5-6-backend/docs/week5-ai-evaluation.md).
Use a frozen model/prompt version, reviewed independent labels and approved
quota. This separate utility can test a single explicitly selected image
against the actual team API using the current active-citizen Firebase ID
token in the environment variable RASAD_EVALUATION_TOKEN:

    python evaluation/run_evaluation.py --endpoint "http://127.0.0.1:8000/ai/predict" --case "images/pothole/001.jpg" --privacy-cleared

Use an approved HTTPS hosted URL only with the backend owner's permission.
Never enter a token into a URL, command argument, source file or report.
No automatic retries or redirects are performed. Do not loop this command
around a dataset; coordinate the pilot and respect 30-second account cooldown,
3 requests/minute, 20/rolling 24 hours and provider quotas. Stop on errors or
quota limits. This utility exports one separate real-mode run per invocation;
use the team's recorder/metrics for the aggregate live report.

Response: aiPredictedCategory (null is unknown), aiConfidence, severity,
suggestedPriority, requiresManualSelection. Prediction receipts are not
retained. Backend official priority is not inferred from confidence.

Outputs: per_image.csv, class_metrics.csv, confusion_matrix.csv, summary.csv
under `evaluation/private/results/`. Unknown results are distinguished
from transport failures; coverage and known-class metrics are included.
Never commit raw results, photos, private manifest, IDs or credentials.

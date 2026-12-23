# Running the evaluator

## Prerequisites

From the project root:

```powershell
python -m pip install -r evaluation/requirements.txt
```

The checked-in dataset was sourced from Wikimedia Commons. Its acquisition
utility and source/license metadata are in `evaluation/dataset/`.

## Unit tests

```powershell
python -m unittest discover -s evaluation/tests -v
```

## Mock pipeline smoke test

```powershell
python evaluation/run_evaluation.py --mock
```

Mock mode echoes the expected manifest label to verify parsing and CSV export.
Its accuracy is synthetic and is **not** a model-performance result. Mock rows
are marked `mode=mock`.

## Real classifier endpoint

Configure the actual classifier URL explicitly; no URL is guessed or enabled
by default:

```powershell
$env:RASAD_EVALUATION_TOKEN = "<short-lived bearer token, if required>"
python evaluation/run_evaluation.py --endpoint "https://<configured-classifier>/predict"
```

The optional token is read from `RASAD_EVALUATION_TOKEN` and is never written to
the CSV files. The request is multipart form data with an `image` field. The
classifier must return JSON containing one of `predicted_category`, `category`,
`prediction`, or `label`, and a category label from the manifest taxonomy.
Optional `confidence` (0..1) and `priority` values are recorded when returned.
Use `--image-field` or `--token-env` if the deployed classifier has a different
contract.

The existing `POST /reports/` endpoint is not a classifier: it requires an
authenticated user, stores a report, and returns a report ID rather than a
prediction. Never point the evaluator at it.

## Outputs

Each run exports `per_image.csv`, `class_metrics.csv`,
`confusion_matrix.csv`, and `summary.csv` to
`evaluation/results/<mode>/<UTC timestamp>/` (or `--output-dir`). Failed connections and invalid classifier responses remain in
the per-image CSV as failures and count as unclassified predictions. A real
run's `mode` is `real`; a mock run's `mode` is `mock`.

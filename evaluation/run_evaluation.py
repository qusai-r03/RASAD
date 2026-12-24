#!/usr/bin/env python3
"""Evaluate a configured complaint-classification HTTP endpoint."""

from __future__ import annotations

import argparse
import csv
import hashlib
import json
import math
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from dataclasses import dataclass
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Callable, Iterable

try:
    from PIL import Image
except ImportError as exc:
    raise SystemExit(
        "Pillow is required to validate dataset images. "
        "Install it with: python -m pip install -r evaluation/requirements.txt"
    ) from exc


ROOT = Path(__file__).resolve().parent
DATASET_ROOT = ROOT / "private" / "dataset"
MANIFEST_PATH = DATASET_ROOT / "manifest.csv"
RESULTS_ROOT = ROOT / "private" / "results"

CLASS_LABELS = (
    "pothole",
    "garbage",
    "damaged_sidewalk",
    "stray_dogs",
    "unknown",
)
UNKNOWN_LABEL = "__unclassified__"
PRIORITY_LABELS = ("high", "medium", "low", "not_applicable")
MANIFEST_FIELDS = (
    "image_path",
    "expected_category",
    "expected_priority",
    "source_url",
    "license",
    "creator",
    "title",
    "tags",
)
RESULT_FIELDS = (
    "image_path",
    "expected_category",
    "predicted_category",
    "expected_priority",
    "predicted_priority",
    "severity",
    "requires_manual_selection",
    "confidence",
    "response_time_ms",
    "status",
    "error",
    "mode",
)


@dataclass(frozen=True)
class Sample:
    image_path: str
    expected_category: str
    expected_priority: str
    source_url: str
    license: str
    creator: str
    title: str
    tags: str
    full_path: Path


@dataclass(frozen=True)
class Prediction:
    category: str
    confidence: float | None = None
    priority: str = ""
    severity: str = ""
    requires_manual_selection: bool | None = None


def _validate_image(path: Path) -> None:
    try:
        if path.stat().st_size > 5 * 1024 * 1024:
            raise ValueError("Image exceeds the 5 MiB contract")
        with Image.open(path) as image:
            if image.format not in {"JPEG", "PNG", "WEBP"}:
                raise ValueError("Unsupported image format")
            image.verify()
    except (OSError, ValueError) as exc:
        raise ValueError(f"Invalid image file: {path}") from exc


def load_manifest(manifest_path: Path = MANIFEST_PATH) -> list[Sample]:
    dataset_root = manifest_path.parent.resolve()
    samples: list[Sample] = []
    seen_paths: set[str] = set()
    seen_hashes: set[str] = set()

    with manifest_path.open("r", encoding="utf-8-sig", newline="") as manifest_file:
        reader = csv.DictReader(manifest_file)
        if reader.fieldnames is None or not set(MANIFEST_FIELDS).issubset(reader.fieldnames):
            raise ValueError(
                "Manifest must include columns: " + ", ".join(MANIFEST_FIELDS)
            )

        for line_number, row in enumerate(reader, start=2):
            image_path = (row.get("image_path") or "").strip()
            expected_category = (row.get("expected_category") or "").strip()
            expected_priority = (row.get("expected_priority") or "").strip()
            if not image_path:
                raise ValueError(f"Missing image_path at manifest line {line_number}")
            if expected_category not in CLASS_LABELS:
                raise ValueError(
                    f"Unsupported expected_category at manifest line {line_number}: "
                    f"{expected_category!r}"
                )
            if expected_priority not in PRIORITY_LABELS:
                raise ValueError(
                    f"Unsupported expected_priority at manifest line {line_number}: "
                    f"{expected_priority!r}"
                )
            if expected_category == "unknown" and expected_priority != "not_applicable":
                raise ValueError(
                    f"Unknown samples must use not_applicable priority "
                    f"at manifest line {line_number}"
                )
            if not (row.get("source_url") or "").strip() or not (row.get("license") or "").strip():
                raise ValueError(
                    f"Missing source_url or license at manifest line {line_number}"
                )

            relative_path = Path(image_path)
            if relative_path.is_absolute() or ".." in relative_path.parts:
                raise ValueError(
                    f"image_path must stay inside the dataset directory "
                    f"at manifest line {line_number}"
                )
            full_path = (dataset_root / relative_path).resolve()
            if dataset_root not in full_path.parents:
                raise ValueError(
                    f"image_path escapes the dataset directory "
                    f"at manifest line {line_number}"
                )
            normalized_path = relative_path.as_posix().casefold()
            if normalized_path in seen_paths:
                raise ValueError(f"Duplicate image_path at manifest line {line_number}")
            seen_paths.add(normalized_path)
            if not full_path.is_file():
                raise ValueError(
                    f"Image does not exist at manifest line {line_number}: {image_path}"
                )
            _validate_image(full_path)

            digest = hashlib.sha256(full_path.read_bytes()).hexdigest()
            if digest in seen_hashes:
                raise ValueError(
                    f"Duplicate image content at manifest line {line_number}: {image_path}"
                )
            seen_hashes.add(digest)
            samples.append(
                Sample(
                    image_path=image_path,
                    expected_category=expected_category,
                    expected_priority=expected_priority,
                    source_url=(row.get("source_url") or "").strip(),
                    license=(row.get("license") or "").strip(),
                    creator=(row.get("creator") or "").strip(),
                    title=(row.get("title") or "").strip(),
                    tags=(row.get("tags") or "").strip(),
                    full_path=full_path,
                )
            )
    if not samples:
        raise ValueError(f"No dataset rows found in {manifest_path}")
    return samples


def _response_category(payload: Any) -> Prediction:
    """Parse the team's /ai/predict contract; discard prediction receipts."""
    if not isinstance(payload, dict) or payload.get("success") is not True:
        raise ValueError("Classifier response must be a successful JSON object")
    if "aiPredictedCategory" not in payload:
        raise ValueError("Classifier response has no aiPredictedCategory field")
    category = payload["aiPredictedCategory"]
    if category is None:
        category = "unknown"
    if category not in CLASS_LABELS:
        raise ValueError(f"Classifier returned unsupported category: {category}")
    confidence = payload.get("aiConfidence")
    if isinstance(confidence, bool) or not isinstance(confidence, (int, float)) or not math.isfinite(confidence) or not 0 <= confidence <= 1:
        raise ValueError("Confidence must be a number from 0 to 1")
    severity = payload.get("severity")
    if severity not in ("low", "medium", "high", "unknown"):
        raise ValueError("Unsupported severity")
    priority = payload.get("suggestedPriority")
    if priority not in (None, "low", "medium", "high"):
        raise ValueError("Unsupported suggested priority")
    manual = payload.get("requiresManualSelection")
    if not isinstance(manual, bool):
        raise ValueError("requiresManualSelection must be boolean")
    expected_manual = category == "unknown" or confidence < 0.70
    if manual != expected_manual or (category == "unknown" and severity != "unknown"):
        raise ValueError("Classifier response violates manual/unknown policy")
    expected_priority = None if manual or severity == "unknown" else severity
    if priority != expected_priority:
        raise ValueError("Classifier response violates priority suppression policy")
    return Prediction(category, float(confidence), priority or "", severity, manual)


def make_multipart_request(
    endpoint: str,
    image_path: Path,
    image_field: str = "image",
    token: str = "",
) -> urllib.request.Request:
    boundary = "----rasad-evaluation-" + uuid.uuid4().hex
    with Image.open(image_path) as img:
        content_type = {"JPEG": "image/jpeg", "PNG": "image/png", "WEBP": "image/webp"}[img.format]
    filename = "sample." + {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}[content_type]
    image_bytes = image_path.read_bytes()
    body = (
        f"--{boundary}\r\n"
        f'Content-Disposition: form-data; name="{image_field}"; filename="{filename}"\r\n'
        f"Content-Type: {content_type}\r\n\r\n"
    ).encode("utf-8") + image_bytes + f"\r\n--{boundary}--\r\n".encode("ascii")
    headers = {"Content-Type": f"multipart/form-data; boundary={boundary}"}
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return urllib.request.Request(endpoint, data=body, headers=headers, method="POST")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def http_predictor(
    endpoint: str,
    timeout: float = 30,
    image_field: str = "image",
    token: str = "",
) -> Callable[[Sample], Prediction]:
    def predict(sample: Sample) -> Prediction:
        request = make_multipart_request(endpoint, sample.full_path, image_field, token)
        with urllib.request.build_opener(NoRedirect()).open(request, timeout=timeout) as response:
            payload = json.loads(response.read().decode("utf-8"))
        return _response_category(payload)

    return predict


def mock_predictor(sample: Sample) -> Prediction:
    """Echo labels only to smoke-test the evaluation pipeline, never model quality."""
    return Prediction(sample.expected_category, confidence=1.0, priority="" if sample.expected_priority == "not_applicable" else sample.expected_priority, severity="unknown" if sample.expected_priority == "not_applicable" else sample.expected_priority, requires_manual_selection=sample.expected_category == "unknown")


def _safe_predict(predictor: Callable[[Sample], Prediction], sample: Sample) -> dict[str, Any]:
    start = time.perf_counter()
    try:
        prediction = predictor(sample)
        if not isinstance(prediction, Prediction):
            raise ValueError("Predictor did not return a Prediction")
        if prediction.category not in CLASS_LABELS:
            raise ValueError(f"Unsupported predicted category: {prediction.category}")
        if prediction.confidence is not None and (
            not math.isfinite(prediction.confidence)
            or not 0 <= prediction.confidence <= 1
        ):
            raise ValueError("Confidence must be a number from 0 to 1")
        if prediction.priority and prediction.priority not in PRIORITY_LABELS:
            raise ValueError(f"Unsupported predicted priority: {prediction.priority}")
        return {
            "predicted_category": prediction.category,
            "predicted_priority": prediction.priority,
            "severity": prediction.severity,
            "requires_manual_selection": prediction.requires_manual_selection,
            "confidence": prediction.confidence,
            "response_time_ms": round((time.perf_counter() - start) * 1000, 3),
            "status": "ok",
            "error": "",
        }
    except urllib.error.HTTPError as exc:
        status = "http_error"
        error = f"HTTP {exc.code}: {exc.reason}"
    except (urllib.error.URLError, TimeoutError, OSError) as exc:
        status = "connection_error"
        error = str(exc)
    except (ValueError, json.JSONDecodeError) as exc:
        status = "invalid_response"
        error = str(exc)
    return {
        "predicted_category": UNKNOWN_LABEL,
        "predicted_priority": "",
        "severity": "",
        "requires_manual_selection": None,
        "confidence": None,
        "response_time_ms": round((time.perf_counter() - start) * 1000, 3),
        "status": status,
        "error": error,
    }


def confusion_matrix(rows: Iterable[dict[str, Any]]) -> tuple[list[str], list[list[int]]]:
    labels = [*CLASS_LABELS, UNKNOWN_LABEL]
    indices = {label: index for index, label in enumerate(labels)}
    matrix = [[0 for _ in labels] for _ in labels]
    for row in rows:
        actual = row["expected_category"]
        predicted = row["predicted_category"]
        matrix[indices[actual]][indices.get(predicted, indices[UNKNOWN_LABEL])] += 1
    return labels, matrix


def calculate_metrics(rows: list[dict[str, Any]]) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    labels, matrix = confusion_matrix(rows)
    total = len(rows)
    correct = sum(matrix[index][index] for index in range(len(CLASS_LABELS)))
    per_class: list[dict[str, Any]] = []
    for index, label in enumerate(labels):
        true_positive = matrix[index][index]
        false_positive = sum(matrix[actual][index] for actual in range(len(labels)) if actual != index)
        false_negative = sum(matrix[index][predicted] for predicted in range(len(labels)) if predicted != index)
        precision = true_positive / (true_positive + false_positive) if true_positive + false_positive else 0.0
        recall = true_positive / (true_positive + false_negative) if true_positive + false_negative else 0.0
        f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
        support = sum(matrix[index])
        per_class.append(
            {
                "category": label,
                "precision": precision,
                "recall": recall,
                "f1_score": f1,
                "support": support,
            }
        )

    scored_classes = [row for row in per_class if row["support"] > 0]
    summary = {
        "sample_count": total,
        "accuracy": correct / total if total else 0.0,
        "macro_precision": (
            sum(row["precision"] for row in scored_classes) / len(scored_classes)
            if scored_classes
            else 0.0
        ),
        "macro_recall": (
            sum(row["recall"] for row in scored_classes) / len(scored_classes)
            if scored_classes
            else 0.0
        ),
        "macro_f1": (
            sum(row["f1_score"] for row in scored_classes) / len(scored_classes)
            if scored_classes
            else 0.0
        ),
        "mean_response_time_ms": (
            sum(float(row["response_time_ms"]) for row in rows) / total if total else 0.0
        ),
    }
    known = [row for row in rows if row["expected_category"] != "unknown"]
    unknown = [row for row in rows if row["expected_category"] == "unknown"]
    known_ok = [row for row in known if row["status"] == "ok"]
    covered = [row for row in known_ok if row.get("requires_manual_selection") is False]
    successful = [row for row in rows if row["status"] == "ok"]
    def ratio(n, d):
        return n / d if d else None
    summary.update({
        "known_accuracy_all_attempts": ratio(sum(row["predicted_category"] == row["expected_category"] for row in known), len(known)),
        "known_accuracy_successful_calls": ratio(sum(row["predicted_category"] == row["expected_category"] for row in known_ok), len(known_ok)),
        "unknown_detection_all_attempts": ratio(sum(row["status"] == "ok" and row["predicted_category"] == "unknown" for row in unknown), len(unknown)),
        "known_coverage": ratio(len(covered), len(known)),
        "selective_accuracy": ratio(sum(row["predicted_category"] == row["expected_category"] for row in covered), len(covered)),
        "api_success_rate": ratio(len(successful), total),
    })
    return summary, per_class


def _write_csv(path: Path, fieldnames: list[str], rows: Iterable[dict[str, Any]]) -> None:
    with path.open("w", encoding="utf-8-sig", newline="") as output_file:
        writer = csv.DictWriter(output_file, fieldnames=fieldnames, extrasaction="ignore")
        writer.writeheader()
        writer.writerows(rows)


def export_results(
    output_dir: Path,
    rows: list[dict[str, Any]],
    mode: str,
    endpoint: str = "",
) -> dict[str, Any]:
    output_dir.mkdir(parents=True, exist_ok=True)
    summary, class_metrics = calculate_metrics(rows)
    summary.update(
        {
            "mode": mode,
            "endpoint": endpoint,
            "successful_responses": sum(row["status"] == "ok" for row in rows),
            "failed_responses": sum(row["status"] != "ok" for row in rows),
        }
    )
    labels, matrix = confusion_matrix(rows)
    _write_csv(output_dir / "per_image.csv", list(RESULT_FIELDS), rows)
    _write_csv(
        output_dir / "class_metrics.csv",
        ["category", "precision", "recall", "f1_score", "support"],
        class_metrics,
    )
    matrix_rows = [
        {"expected_category": label, **dict(zip(labels, values))}
        for label, values in zip(labels, matrix)
    ]
    _write_csv(output_dir / "confusion_matrix.csv", ["expected_category", *labels], matrix_rows)
    _write_csv(output_dir / "summary.csv", list(summary), [summary])
    return summary


def evaluate(
    samples: list[Sample],
    predictor: Callable[[Sample], Prediction],
    mode: str,
) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for sample in samples:
        prediction = _safe_predict(predictor, sample)
        rows.append(
            {
                "image_path": sample.image_path,
                "expected_category": sample.expected_category,
                "predicted_category": prediction["predicted_category"],
                "expected_priority": sample.expected_priority,
                "predicted_priority": prediction["predicted_priority"],
                "severity": prediction["severity"],
                "requires_manual_selection": prediction["requires_manual_selection"],
                "confidence": prediction["confidence"],
                "response_time_ms": prediction["response_time_ms"],
                "status": prediction["status"],
                "error": prediction["error"],
                "mode": mode,
            }
        )
    return rows


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--endpoint", help="Configured classifier endpoint URL")
    mode.add_argument(
        "--mock",
        action="store_true",
        help="Echo expected labels to smoke-test CSV generation; not model evaluation",
    )
    parser.add_argument("--manifest", type=Path, default=MANIFEST_PATH)
    parser.add_argument("--case", help="Exact manifest image_path; mandatory for one live call")
    parser.add_argument("--privacy-cleared", action="store_true", help="Confirm image approved for provider use")
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--timeout", type=float, default=30)
    parser.add_argument("--image-field", default="image")
    parser.add_argument(
        "--token-env",
        default="RASAD_EVALUATION_TOKEN",
        help="Environment variable containing an optional Bearer token",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        samples = load_manifest(args.manifest)
        if args.mock:
            predictor = mock_predictor
            mode = "mock"
        else:
            endpoint = urllib.parse.urlsplit(args.endpoint)
            if (endpoint.scheme != "https" and not (endpoint.scheme == "http" and endpoint.hostname in {"127.0.0.1", "localhost"})) or not endpoint.hostname or endpoint.path != "/ai/predict" or endpoint.query or endpoint.fragment or endpoint.username or endpoint.password:
                raise ValueError("Use the approved HTTPS /ai/predict endpoint or local emulator")
            if not args.privacy_cleared or not args.case:
                raise ValueError("Live mode requires --privacy-cleared and --case; one call only")
            samples = [sample for sample in samples if sample.image_path == args.case]
            if len(samples) != 1:
                raise ValueError("--case must match exactly one manifest row")
            token = os.environ.get(args.token_env, "").strip()
            if not token:
                raise ValueError("An active-citizen Firebase ID token is required")
            if args.timeout <= 0:
                raise ValueError("Timeout must be greater than zero")
            if not args.image_field.strip():
                raise ValueError("Image field name cannot be empty")
            predictor = http_predictor(
                args.endpoint,
                timeout=args.timeout,
                image_field=args.image_field,
                token=token,
            )
            mode = "real"
            endpoint_url = args.endpoint
        endpoint_url = "" if args.mock else args.endpoint
        rows = evaluate(samples, predictor, mode)
        output_dir = args.output_dir or (
            RESULTS_ROOT
            / mode
            / datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        )
        summary = export_results(output_dir, rows, mode, endpoint_url)
    except (OSError, ValueError, csv.Error) as exc:
        print(f"Evaluation failed: {exc}", file=sys.stderr)
        return 2

    print(json.dumps(summary, indent=2))
    if mode == "mock":
        print("MOCK ONLY: these results validate the pipeline, not classifier performance.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

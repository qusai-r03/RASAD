"""Offline classification metrics for independently labeled RASD evaluation cases.

Run: python -m backend.ai.evaluation --results backend/private/ai-evaluation/results.jsonl
No provider requests are made by this module.
"""
import argparse
import json
import math
from pathlib import Path
from statistics import mean, median

LABELS = ("pothole", "garbage", "damaged_sidewalk", "stray_dogs", "unknown")
KNOWN_LABELS = LABELS[:-1]
SEVERITIES = ("low", "medium", "high", "unknown")


def ratio(numerator, denominator):
    return numerator / denominator if denominator else None


def validate_rows(rows):
    seen_ids, seen_images = set(), set()
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("Every evaluation row must be an object")
        case = row.get("caseId")
        digest = row.get("imageSha256")
        if not isinstance(case, str) or not case.strip() or case in seen_ids:
            raise ValueError("Missing or duplicate caseId")
        if (not isinstance(digest, str) or len(digest) != 64
                or any(c not in "0123456789abcdef" for c in digest)
                or digest in seen_images):
            raise ValueError("Invalid or duplicate image digest")
        seen_ids.add(case)
        seen_images.add(digest)
        if row.get("expectedCategory") not in LABELS:
            raise ValueError("Invalid expected category")
        if row.get("expectedSeverity") not in (*SEVERITIES, None):
            raise ValueError("Invalid expected severity")
        latency = row.get("latencySeconds")
        if (type(latency) not in (int, float)
                or not math.isfinite(latency) or latency < 0):
            raise ValueError("Invalid latency")
        if type(row.get("httpStatus")) is not int or not 100 <= row["httpStatus"] <= 599:
            raise ValueError("Invalid HTTP status")
        if row["httpStatus"] == 200:
            if row.get("predictedCategory") not in LABELS:
                raise ValueError("Invalid predicted category")
            confidence = row.get("confidence")
            if (type(confidence) not in (int, float)
                    or not math.isfinite(confidence) or not 0 <= confidence <= 1):
                raise ValueError("Invalid confidence")
            if type(row.get("requiresManualSelection")) is not bool:
                raise ValueError("Invalid manual selection flag")
            if row.get("severity") not in SEVERITIES:
                raise ValueError("Invalid predicted severity")
            manual = row["predictedCategory"] == "unknown" or confidence < 0.70
            if row["requiresManualSelection"] != manual:
                raise ValueError("Manual fallback mismatch")
            priority = None if manual or row["severity"] == "unknown" else row["severity"]
            if "suggestedPriority" not in row or row["suggestedPriority"] != priority:
                raise ValueError("Priority mismatch")
    return rows


def load_rows(path):
    path = Path(path)
    if not path.exists():
        return []
    with path.open(encoding="utf-8") as stream:
        rows = [json.loads(line) for line in stream if line.strip()]
    return validate_rows(rows)


def evaluate(rows):
    rows = validate_rows(list(rows))
    successful = [r for r in rows if r["httpStatus"] == 200]
    known = [r for r in rows if r["expectedCategory"] in KNOWN_LABELS]
    known_success = [r for r in successful if r["expectedCategory"] in KNOWN_LABELS]
    unknown = [r for r in rows if r["expectedCategory"] == "unknown"]
    unknown_success = [r for r in successful if r["expectedCategory"] == "unknown"]
    accepted = [r for r in known_success if not r["requiresManualSelection"]]
    matrix = {actual: {predicted: 0 for predicted in LABELS} for actual in LABELS}
    for r in successful:
        matrix[r["expectedCategory"]][r["predictedCategory"]] += 1

    per_class = {}
    for label in KNOWN_LABELS:
        tp = matrix[label][label]
        predicted_count = sum(matrix[actual][label] for actual in LABELS)
        support = sum(matrix[label].values())
        precision = ratio(tp, predicted_count)
        recall = ratio(tp, support)
        f1 = ratio(2 * tp, predicted_count + support)
        per_class[label] = {"precision": precision, "recall": recall, "f1": f1,
                            "supportSuccessful": support,
                            "supportAll": sum(r["expectedCategory"] == label for r in rows)}

    correct_known = sum(r["expectedCategory"] == r["predictedCategory"] for r in known_success)
    correct_unknown = sum(r["predictedCategory"] == "unknown" for r in unknown_success)
    correct_accepted = sum(r["expectedCategory"] == r["predictedCategory"] for r in accepted)
    severity_labeled = [r for r in rows if r.get("expectedSeverity") in SEVERITIES[:-1]]
    severity_success = [r for r in severity_labeled if r["httpStatus"] == 200]
    latencies = [r["latencySeconds"] for r in successful]
    errors = {}
    for r in rows:
        if r["httpStatus"] != 200:
            status = str(r["httpStatus"])
            errors[status] = errors.get(status, 0) + 1
    supported_f1 = [m["f1"] for m in per_class.values()
                    if m["supportSuccessful"] and m["f1"] is not None]
    return {
        "attempted": len(rows), "successful": len(successful),
        "apiSuccessRate": ratio(len(successful), len(rows)), "httpErrors": errors,
        "knownCases": len(known), "knownSuccessful": len(known_success),
        "knownAccuracySuccessful": ratio(correct_known, len(known_success)),
        "knownAccuracyAllAttempts": ratio(correct_known, len(known)),
        "unknownCases": len(unknown), "unknownSuccessful": len(unknown_success),
        "unknownDetectionSuccessful": ratio(correct_unknown, len(unknown_success)),
        "unknownDetectionAllAttempts": ratio(correct_unknown, len(unknown)),
        "knownCoverageAllAttempts": ratio(len(accepted), len(known)),
        "knownSelectiveAccuracy": ratio(correct_accepted, len(accepted)),
        "macroF1SupportedKnownClasses": mean(supported_f1) if supported_f1 else None,
        "perClass": per_class, "confusionMatrixSuccessful": matrix,
        "severityLabeledCases": len(severity_labeled),
        "severityAccuracySuccessful": ratio(sum(r["severity"] == r["expectedSeverity"]
                                                for r in severity_success), len(severity_success)),
        "severityAccuracyAllAttempts": ratio(sum(r["severity"] == r["expectedSeverity"]
                                                 for r in severity_success), len(severity_labeled)),
        "meanLatencySecondsSuccessful": mean(latencies) if latencies else None,
        "medianLatencySecondsSuccessful": median(latencies) if latencies else None,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", default="backend/private/ai-evaluation/results.jsonl")
    args = parser.parse_args()
    rows = load_rows(args.results)
    if not rows:
        parser.error("No labeled evaluation results found")
    print(json.dumps(evaluate(rows), indent=2, allow_nan=False))


if __name__ == "__main__":
    main()

"""Generate a Markdown report and confusion-matrix SVG from recorded cases.

No network requests are made. Keep outputs private until reviewed.
"""
import argparse
from pathlib import Path

from backend.ai.evaluation import LABELS, evaluate, load_rows


def percent(value):
    return "N/A" if value is None else f"{value:.1%}"


def table_text(value):
    if value is None:
        return "N/A"
    return str(value).replace("\\", "\\\\").replace("|", "\\|").replace("\n", " ").replace("\r", " ")


def render_report(rows):
    metrics = evaluate(rows)
    lines = [
        "# AI evaluation report",
        "",
        "## Sample and results",
        "",
        f"Recorded attempts: {metrics['attempted']}",
        f"Successful responses: {metrics['successful']}",
        f"Known accuracy (successful): {percent(metrics['knownAccuracySuccessful'])}",
        f"Known accuracy (all attempts): {percent(metrics['knownAccuracyAllAttempts'])}",
        f"Unknown detection (all attempts): {percent(metrics['unknownDetectionAllAttempts'])}",
        f"Known coverage: {percent(metrics['knownCoverageAllAttempts'])}",
        f"Selective accuracy: {percent(metrics['knownSelectiveAccuracy'])}",
        f"Macro F1 (supported classes): {percent(metrics['macroF1SupportedKnownClasses'])}",
        f"Mean successful latency (seconds): {metrics['meanLatencySecondsSuccessful']}",
        f"Median successful latency (seconds): {metrics['medianLatencySecondsSuccessful']}",
        f"Severity accuracy (labeled successful cases): {percent(metrics['severityAccuracySuccessful'])}",
        f"Severity labeled cases: {metrics['severityLabeledCases']}",
        f"HTTP error counts: {metrics['httpErrors']}",
        "",
        "## Per-class metrics",
        "",
        "| Class | All cases | Successful | Precision | Recall | F1 |",
        "| --- | ---: | ---: | ---: | ---: | ---: |",
    ]
    for label, values in metrics["perClass"].items():
        lines.append(
            f"| {label} | {values['supportAll']} | {values['supportSuccessful']} | "
            f"{percent(values['precision'])} | {percent(values['recall'])} | "
            f"{percent(values['f1'])} |"
        )
    lines += ["", "## Confusion matrix", "", "Rows are expected labels. Only successful responses are included.",
              "", "| Expected / predicted | " + " | ".join(LABELS) + " |",
              "| --- | " + " | ".join("---:" for _ in LABELS) + " |"]
    matrix = metrics["confusionMatrixSuccessful"]
    for actual in LABELS:
        lines.append(f"| {actual} | " + " | ".join(str(matrix[actual][p]) for p in LABELS) + " |")
    lines += ["", "## Recorded cases", "",
              "| Case | Expected | Predicted | Confidence | Severity | Priority | Seconds | Manual | HTTP |",
              "| --- | --- | --- | ---: | --- | --- | ---: | --- | ---: |"]
    for row in rows:
        ok = row["httpStatus"] == 200
        values = [row["caseId"], row["expectedCategory"],
                  row.get("predictedCategory") if ok else None,
                  row.get("confidence") if ok else None,
                  row.get("severity") if ok else None,
                  row.get("suggestedPriority") if ok else None,
                  row["latencySeconds"],
                  row.get("requiresManualSelection") if ok else None,
                  row["httpStatus"]]
        lines.append("| " + " | ".join(table_text(value) for value in values) + " |")
    lines += ["", "## Error analysis", "",
              "| Case | Expected | Observed | Confidence | Manual |",
              "| --- | --- | --- | ---: | --- |"]
    for index, row in enumerate(rows, 1):
        status = row["httpStatus"]
        predicted = row.get("predictedCategory") if status == 200 else f"HTTP {status}"
        if predicted != row["expectedCategory"]:
            confidence = row.get("confidence") if status == 200 else None
            manual = row.get("requiresManualSelection") if status == 200 else None
            lines.append(f"| {index} | {row['expectedCategory']} | {predicted} | "
                         f"{confidence if confidence is not None else 'N/A'} | "
                         f"{manual if manual is not None else 'N/A'} |")
    lines += ["", "## Limitations", "",
              "Review sample selection, independent labels, prompt version, model and collection date before interpreting these results.",
              "Confidence is subjective and is not a calibrated probability. Small pilots do not establish real-world accuracy.",
              "Transport failures absent from the input must be documented separately. Severity and priority require independent review.", ""]
    return "\n".join(lines)


def render_matrix_svg(matrix):
    # Labels are fixed constants and counts are produced by the evaluator.
    cell, left, top = 110, 160, 90
    width, height = left + cell * len(LABELS) + 20, top + cell * len(LABELS) + 35
    maximum = max(1, *(matrix[a][p] for a in LABELS for p in LABELS))
    parts = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}">',
             '<rect width="100%" height="100%" fill="white"/>',
             '<g font-family="sans-serif" font-size="12" fill="#172033">']
    for i, label in enumerate(LABELS):
        parts.append(f'<text x="{left + i * cell + cell // 2}" y="65" text-anchor="middle">{label}</text>')
        parts.append(f'<text x="{left - 8}" y="{top + i * cell + cell // 2}" text-anchor="end">{label}</text>')
    for i, actual in enumerate(LABELS):
        for j, predicted in enumerate(LABELS):
            count = matrix[actual][predicted]
            shade = round(245 - 150 * count / maximum)
            x, y = left + j * cell, top + i * cell
            parts.append(f'<rect x="{x}" y="{y}" width="{cell}" height="{cell}" fill="rgb({shade},{shade},255)" stroke="white"/>')
            parts.append(f'<text x="{x + cell // 2}" y="{y + cell // 2}" text-anchor="middle">{count}</text>')
    parts.append("</g></svg>")
    return "".join(parts)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--results", required=True)
    parser.add_argument("--output", required=True, help="Private output directory")
    args = parser.parse_args()
    rows = load_rows(args.results)
    if not rows:
        parser.error("No recorded results found")
    output = Path(args.output)
    output.mkdir(parents=True, exist_ok=True)
    (output / "report.md").write_text(render_report(rows), encoding="utf-8")
    matrix = evaluate(rows)["confusionMatrixSuccessful"]
    (output / "confusion-matrix.svg").write_text(render_matrix_svg(matrix), encoding="utf-8")


if __name__ == "__main__":
    main()

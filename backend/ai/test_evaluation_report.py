import unittest
import xml.etree.ElementTree as ET

from backend.ai.evaluation import evaluate
from backend.ai.evaluation_report import render_matrix_svg, render_report


def case(index, expected, predicted=None, status=200):
    row = {
        "caseId": f"test-{index}",
        "imageSha256": f"{index:064x}",
        "expectedCategory": expected,
        "httpStatus": status,
        "latencySeconds": 1.5,
    }
    if status == 200:
        manual = predicted == "unknown"
        row.update(predictedCategory=predicted, confidence=0.9,
                   severity="unknown", suggestedPriority=None,
                   requiresManualSelection=manual)
    return row


class ReportTests(unittest.TestCase):
    def test_report_uses_recorded_cases_and_failures(self):
        rows = [case(1, "pothole", "pothole"),
                case(2, "garbage", "unknown"),
                case(3, "unknown", status=503)]
        report = render_report(rows)
        self.assertIn("Recorded attempts: 3", report)
        self.assertIn("Successful responses: 2", report)
        self.assertIn("Known accuracy (successful): 50.0%", report)
        self.assertIn("| 2 | garbage | unknown |", report)
        self.assertIn("| 3 | unknown | HTTP 503 |", report)

    def test_undefined_metrics_are_not_reported_as_zero(self):
        self.assertIn("Known accuracy (successful): N/A", render_report([]))

    def test_svg_is_valid_and_matches_successful_matrix(self):
        matrix = evaluate([case(1, "pothole", "pothole")])["confusionMatrixSuccessful"]
        root = ET.fromstring(render_matrix_svg(matrix))
        self.assertEqual(root.tag, "{http://www.w3.org/2000/svg}svg")
        texts = [element.text for element in root.iter() if element.tag.endswith("}text")]
        self.assertEqual(texts.count("1"), 1)

    def test_invalid_rows_are_rejected(self):
        with self.assertRaises(ValueError):
            render_report([case(1, "pothole", "pothole")] * 2)

    def test_case_ledger_includes_latency_and_escapes_table_cells(self):
        row = case(1, "pothole", "pothole")
        row["caseId"] = "sample|one"
        report = render_report([row])
        self.assertIn("sample\\|one", report)
        self.assertIn("| 1.5 |", report)
        self.assertIn("Median successful latency (seconds): 1.5", report)


if __name__ == "__main__":
    unittest.main()

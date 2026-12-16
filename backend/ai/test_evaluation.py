import unittest

from backend.ai.evaluation import evaluate, validate_rows
from backend.ai.evaluation_record import make_row


def row(i, actual, predicted="pothole", status=200, confidence=0.95,
        expected_severity=None, severity="medium"):
    body = {"success": True,
            "aiPredictedCategory": None if predicted == "unknown" else predicted,
            "aiConfidence": confidence, "severity": severity,
            "requiresManualSelection": predicted == "unknown" or confidence < 0.70,
            "suggestedPriority": None if predicted == "unknown" or confidence < 0.70
                                    or severity == "unknown" else severity}
    return make_row(str(i), f"{i:064x}", actual, expected_severity, status, body, 2.0)


class EvaluationTests(unittest.TestCase):
    def test_empty_metrics_undefined(self):
        result = evaluate([])
        self.assertEqual(result["attempted"], 0)
        self.assertIsNone(result["knownAccuracySuccessful"])
        self.assertIsNone(result["meanLatencySecondsSuccessful"])

    def test_correct_and_wrong_categories(self):
        result = evaluate([row(1, "pothole"), row(2, "garbage"),
                           row(3, "pothole", "unknown")])
        self.assertAlmostEqual(result["knownAccuracySuccessful"], 1 / 3)
        self.assertEqual(result["confusionMatrixSuccessful"]["pothole"]["unknown"], 1)
        self.assertEqual(result["perClass"]["pothole"]["precision"], 0.5)
        self.assertEqual(result["perClass"]["pothole"]["recall"], 0.5)

    def test_errors_not_hidden(self):
        result = evaluate([row(1, "pothole"), row(2, "garbage", status=429)])
        self.assertEqual(result["knownAccuracySuccessful"], 1)
        self.assertEqual(result["knownAccuracyAllAttempts"], 0.5)
        self.assertEqual(result["apiSuccessRate"], 0.5)
        self.assertEqual(result["httpErrors"], {"429": 1})

    def test_unknown_separate(self):
        result = evaluate([row(1, "unknown", "unknown"), row(2, "unknown", "pothole"),
                           row(3, "pothole")])
        self.assertEqual(result["unknownDetectionSuccessful"], 0.5)
        self.assertEqual(result["knownAccuracySuccessful"], 1)
        self.assertEqual(result["perClass"]["pothole"]["precision"], 0.5)

    def test_selective_accuracy(self):
        result = evaluate([row(1, "pothole"), row(2, "garbage", confidence=0.5)])
        self.assertEqual(result["knownCoverageAllAttempts"], 0.5)
        self.assertEqual(result["knownSelectiveAccuracy"], 1)
        self.assertEqual(result["knownAccuracySuccessful"], 0.5)

    def test_severity_and_latency(self):
        result = evaluate([row(1, "pothole", expected_severity="medium"),
                           row(2, "garbage", expected_severity="high"),
                           row(3, "pothole", expected_severity="medium", status=503)])
        self.assertEqual(result["severityAccuracySuccessful"], 0.5)
        self.assertAlmostEqual(result["severityAccuracyAllAttempts"], 1 / 3)
        self.assertEqual(result["medianLatencySecondsSuccessful"], 2)

    def test_duplicate_case_rejected(self):
        first = row(1, "pothole")
        with self.assertRaises(ValueError):
            validate_rows([first, {**row(2, "garbage"), "caseId": first["caseId"]}])

    def test_duplicate_image_rejected(self):
        first = row(1, "pothole")
        with self.assertRaises(ValueError):
            validate_rows([first, {**row(2, "garbage"), "imageSha256": first["imageSha256"]}])

    def test_contract_mismatch_rejected(self):
        for change in ({"confidence": float("nan")}, {"requiresManualSelection": True},
                       {"suggestedPriority": "high"}, {"predictedCategory": "other"}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                validate_rows([{**row(1, "pothole"), **change}])

    def test_no_sensitive_fields_recorded(self):
        body = {"success": True, "aiPredictedCategory": "pothole",
                "aiConfidence": 0.95, "severity": "medium", "suggestedPriority": "medium",
                "requiresManualSelection": False, "predictionId": "secret-reference",
                "explanation": "private content"}
        recorded = make_row("test", "a" * 64, "pothole", None, 200, body, 1.0)
        self.assertNotIn("predictionId", recorded)
        self.assertNotIn("explanation", recorded)

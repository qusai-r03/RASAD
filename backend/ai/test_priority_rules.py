import unittest

from backend.ai.priority_rules import public_prediction
from backend.ai.schemas import ModelPrediction


class PriorityTests(unittest.TestCase):
    def prediction(self, category="pothole", confidence=0.9, severity="medium"):
        return public_prediction(ModelPrediction(category=category, confidence=confidence,
                                 severity=severity, explanation="Test"))

    def test_known_severity(self):
        for severity in ("low", "medium", "high"):
            self.assertEqual(self.prediction(severity=severity)["suggestedPriority"], severity)

    def test_unknown_category(self):
        result = self.prediction(category="unknown")
        self.assertIsNone(result["aiPredictedCategory"])
        self.assertIsNone(result["suggestedPriority"])
        self.assertTrue(result["requiresManualSelection"])

    def test_low_confidence(self):
        result = self.prediction(confidence=0.69)
        self.assertIsNone(result["suggestedPriority"])
        self.assertTrue(result["requiresManualSelection"])

    def test_threshold(self):
        self.assertFalse(self.prediction(confidence=0.70)["requiresManualSelection"])

    def test_unknown_severity(self):
        self.assertIsNone(self.prediction(severity="unknown")["suggestedPriority"])


    def test_priority_matrix(self):
        for category in ("pothole", "damaged_sidewalk", "garbage", "stray_dogs", "unknown"):
            for confidence in (0, 0.69999, 0.7, 1):
                for severity in ("low", "medium", "high", "unknown"):
                    with self.subTest(category=category, confidence=confidence, severity=severity):
                        result = self.prediction(category, confidence, severity)
                        manual = category == "unknown" or confidence < 0.7
                        self.assertEqual(result["requiresManualSelection"], manual)
                        self.assertEqual(result["suggestedPriority"],
                                         None if manual or severity == "unknown" else severity)
                        if category == "unknown":
                            self.assertEqual(result["severity"], "unknown")
                        self.assertNotIn("priority", result)

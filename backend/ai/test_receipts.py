import unittest
from unittest.mock import patch

from backend.ai.receipts import (
    InvalidPredictionReference, PredictionReceipts, TTL_SECONDS,
)
from backend.ai.schemas import ModelPrediction


class ReceiptTests(unittest.TestCase):
    def setUp(self):
        self.store = PredictionReceipts()
        self.prediction = ModelPrediction(category="pothole", confidence=0.95,
            severity="medium", explanation="Visible depression")
        self.ref = self.store.issue("citizen-a", b"original", self.prediction)

    def test_valid_reference(self):
        result = self.store.resolve(self.ref, "citizen-a", b"original")
        self.assertEqual(result["aiPredictedCategory"], "pothole")
        self.assertEqual(result["suggestedPriority"], "medium")

    def test_other_account_rejected(self):
        with self.assertRaises(InvalidPredictionReference):
            self.store.resolve(self.ref, "citizen-b", b"original")

    def test_changed_image_rejected(self):
        with self.assertRaises(InvalidPredictionReference):
            self.store.resolve(self.ref, "citizen-a", b"modified")

    def test_fabricated_reference_rejected(self):
        with self.assertRaises(InvalidPredictionReference):
            self.store.resolve("fabricated", "citizen-a", b"original")

    def test_expiry(self):
        with patch("backend.ai.receipts.time.monotonic", return_value=100):
            ref = self.store.issue("citizen-a", b"original", self.prediction)
        with patch("backend.ai.receipts.time.monotonic", return_value=100 + TTL_SECONDS):
            with self.assertRaises(InvalidPredictionReference):
                self.store.resolve(ref, "citizen-a", b"original")

    def test_copy_of_prediction(self):
        self.prediction.category = "garbage"
        self.assertEqual(self.store.resolve(self.ref, "citizen-a", b"original")
                         ["aiPredictedCategory"], "pothole")

    def test_restart_invalidates(self):
        with self.assertRaises(InvalidPredictionReference):
            PredictionReceipts().resolve(self.ref, "citizen-a", b"original")

    def test_resolve_does_not_consume(self):
        self.assertEqual(self.store.resolve(self.ref, "citizen-a", b"original"),
                         self.store.resolve(self.ref, "citizen-a", b"original"))

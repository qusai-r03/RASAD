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

    def test_single_use(self):
        result = self.store.consume(self.ref, "citizen-a", b"original")
        self.assertEqual(result["aiPredictedCategory"], "pothole")
        with self.assertRaises(InvalidPredictionReference):
            self.store.consume(self.ref, "citizen-a", b"original")
        with self.assertRaises(InvalidPredictionReference):
            self.store.resolve(self.ref, "citizen-a", b"original")

    def test_invalid_attempt_does_not_consume(self):
        for uid, image in (("citizen-b", b"original"), ("citizen-a", b"changed")):
            with self.assertRaises(InvalidPredictionReference):
                self.store.consume(self.ref, uid, image)
        self.assertEqual(self.store.consume(self.ref, "citizen-a", b"original")
                         ["aiPredictedCategory"], "pothole")

    def test_concurrent_consumption(self):
        from concurrent.futures import ThreadPoolExecutor
        from threading import Barrier
        barrier = Barrier(8)

        def attempt(_):
            barrier.wait(timeout=5)
            try:
                self.store.consume(self.ref, "citizen-a", b"original")
                return True
            except InvalidPredictionReference:
                return False

        with ThreadPoolExecutor(max_workers=8) as executor:
            self.assertEqual(sum(executor.map(attempt, range(8))), 1)

    def test_expired_consume(self):
        with patch("backend.ai.receipts.time.monotonic", return_value=100):
            ref = self.store.issue("citizen-a", b"original", self.prediction)
        with patch("backend.ai.receipts.time.monotonic", return_value=100 + TTL_SECONDS):
            with self.assertRaises(InvalidPredictionReference):
                self.store.consume(ref, "citizen-a", b"original")

    def test_bounded_registry(self):
        # Isolate this capacity test from the real-clock receipt in setUp.
        store = PredictionReceipts()
        with patch("backend.ai.receipts.MAX_RECEIPTS", 2):
            with patch("backend.ai.receipts.time.monotonic", return_value=100):
                first = store.issue("citizen-a", b"a", self.prediction)
            with patch("backend.ai.receipts.time.monotonic", return_value=101):
                second = store.issue("citizen-a", b"b", self.prediction)
            with patch("backend.ai.receipts.time.monotonic", return_value=102):
                third = store.issue("citizen-a", b"c", self.prediction)
                with self.assertRaises(InvalidPredictionReference):
                    store.resolve(first, "citizen-a", b"a")
                store.resolve(second, "citizen-a", b"b")
                store.resolve(third, "citizen-a", b"c")

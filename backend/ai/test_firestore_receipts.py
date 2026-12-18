import hashlib
import unittest

from datetime import datetime, timedelta, timezone
from unittest.mock import Mock

from backend.ai.firestore_receipts import (
    COLLECTION,
    FirestorePredictionReceipts,
)
from backend.ai.receipts import (
    InvalidPredictionReference,
    TTL_SECONDS,
)
from backend.ai.schemas import ModelPrediction


class FirestoreReceiptTests(unittest.TestCase):

    def setUp(self):
        self.now = datetime(
            2026, 12, 18,
            tzinfo=timezone.utc
        )

        self.db = Mock()

        self.receipt_ref = (
            self.db.collection.return_value
            .document.return_value
        )

        self.store = FirestorePredictionReceipts(
            self.db,
            clock=lambda: self.now
        )

        self.prediction = ModelPrediction(
            category="pothole",
            confidence=0.95,
            severity="high",
            explanation="Example prediction",
        )

        self.reference = self.store.issue(
            "citizen-a",
            b"original-image",
            self.prediction
        )

        self.receipt = (
            self.receipt_ref.create.call_args.args[0]
        )

        snapshot = self.receipt_ref.get.return_value

        snapshot.exists = True
        snapshot.to_dict.return_value = self.receipt

        self.transaction = Mock()

        self.report_ref = Mock(
            id="report-1",
            path="reports/report-1"
        )

        self.report_data = {
            "reportId": "report-1",
            "citizenId": "citizen-a",
            "category": "garbage",
            "citizenSelectedCategory": "garbage",
            "officialCategory": None,
            "priority": "medium",
        }

    def stage(self, **overrides):
        arguments = {
            "transaction": self.transaction,
            "reference": self.reference,
            "uid": "citizen-a",
            "image": b"original-image",
            "report_ref": self.report_ref,
            "report_data": self.report_data,
        }

        arguments.update(overrides)

        return self.store.stage_report_creation(
            **arguments
        )

    def assert_rejected(self, **overrides):
        with self.assertRaises(
            InvalidPredictionReference
        ):
            self.stage(**overrides)

        self.transaction.create.assert_not_called()
        self.transaction.update.assert_not_called()

    def test_reference_is_hashed(self):
        expected = hashlib.sha256(
            self.reference.encode("ascii")
        ).hexdigest()

        self.db.collection.assert_called_with(
            COLLECTION
        )

        self.db.collection.return_value.document \
            .assert_called_with(expected)

    def test_receipt_does_not_store_image_or_explanation(self):
        self.assertNotIn("image", self.receipt)

        self.assertNotIn(
            "explanation",
            self.receipt["prediction"]
        )

    def test_expiration_is_ten_minutes(self):
        self.assertEqual(
            self.receipt["expiresAt"],
            self.now + timedelta(
                seconds=TTL_SECONDS
            )
        )

    def test_stages_report_and_consumption(self):
        fields = self.stage()

        self.assertEqual(
            fields["aiPredictedCategory"],
            "pothole"
        )

        self.assertEqual(
            fields["aiConfidence"], 0.95
        )

        self.transaction.create.assert_called_once()
        self.transaction.update.assert_called_once()

    def test_preserves_citizen_and_official_fields(self):
        self.stage()

        data = (
            self.transaction.create.call_args.args[1]
        )

        self.assertEqual(
            data["citizenSelectedCategory"],
            "garbage"
        )

        self.assertIsNone(
            data["officialCategory"]
        )

        self.assertEqual(
            data["priority"], "medium"
        )

    def test_overrides_untrusted_ai_fields(self):
        self.report_data["aiConfidence"] = 1.0

        self.report_data["aiPredictedCategory"] = (
            "stray_dogs"
        )

        self.stage()

        data = (
            self.transaction.create.call_args.args[1]
        )

        self.assertEqual(
            data["aiConfidence"], 0.95
        )

        self.assertEqual(
            data["aiPredictedCategory"],
            "pothole"
        )

    def test_expired_receipt_is_rejected(self):
        self.now += timedelta(
            seconds=TTL_SECONDS
        )

        self.assert_rejected()

    def test_changed_image_is_rejected(self):
        self.assert_rejected(
            image=b"changed-image"
        )

    def test_wrong_owner_is_rejected(self):
        self.report_data["citizenId"] = (
            "citizen-b"
        )

        self.assert_rejected(
            uid="citizen-b"
        )

    def test_consumed_reference_is_rejected(self):
        self.receipt["usedAt"] = self.now

        self.receipt["reportId"] = (
            "previous-report"
        )

        self.assert_rejected()

    def test_forged_reference_is_rejected(self):
        self.assert_rejected(
            reference="fake-token"
        )

    def test_nonexistent_reference_is_rejected(self):
        self.receipt_ref.get.return_value.exists = (
            False
        )

        self.assert_rejected()

    def test_invalid_stored_confidence_is_rejected(self):
        self.receipt["prediction"]["confidence"] = 2

        self.assert_rejected()

    def test_wrong_report_document_is_rejected(self):
        self.report_ref.path = (
            "employees/report-1"
        )

        self.assert_rejected()


if __name__ == "__main__":
    unittest.main()

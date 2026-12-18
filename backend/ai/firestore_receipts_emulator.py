"""Integration tests against an isolated local Firestore Emulator."""

import os
import unittest

from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from uuid import uuid4

from google.api_core.exceptions import AlreadyExists
from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore

from backend.ai.firestore_receipts import (
    FirestorePredictionReceipts,
)
from backend.ai.receipts import (
    InvalidPredictionReference,
)
from backend.ai.schemas import ModelPrediction


PROJECT = "demo-rasd"


def create_client():
    if (
        os.environ.get("GCLOUD_PROJECT") != PROJECT
        or os.environ.get("FIRESTORE_EMULATOR_HOST")
        != "127.0.0.1:8080"
    ):
        raise RuntimeError(
            "Refusing to run outside the local demo emulator"
        )

    return firestore.Client(
        project=PROJECT,
        credentials=AnonymousCredentials(),
    )


class FirestoreReceiptIntegrationTests(
    unittest.TestCase
):

    @classmethod
    def setUpClass(cls):
        cls.db = create_client()

    @classmethod
    def tearDownClass(cls):
        cls.db.close()

    def setUp(self):
        self.uid = "test-" + uuid4().hex

        self.image = b"synthetic-image"

        self.store = FirestorePredictionReceipts(
            self.db
        )

        self.reference = self.store.issue(
            self.uid,
            self.image,
            ModelPrediction(
                category="pothole",
                confidence=0.95,
                severity="high",
                explanation="Synthetic test",
            ),
        )

    def report_reference(self):
        return self.db.collection(
            "reports"
        ).document()

    def submit(self, report_ref, store=None):
        store = store or self.store

        data = {
            "reportId": report_ref.id,
            "citizenId": self.uid,
            "category": "garbage",
            "citizenSelectedCategory": "garbage",
            "officialCategory": None,
            "priority": "medium",
        }

        @firestore.transactional
        def commit(transaction):
            return store.stage_report_creation(
                transaction,
                self.reference,
                self.uid,
                self.image,
                report_ref,
                data,
            )

        return commit(
            store.db.transaction()
        )

    def receipt_data(self):
        return self.store._document(
            self.reference
        ).get().to_dict()

    def test_atomic_report_creation(self):
        report = self.report_reference()

        self.submit(report)

        saved = report.get().to_dict()

        self.assertEqual(
            saved["aiPredictedCategory"],
            "pothole"
        )

        self.assertEqual(
            saved["aiConfidence"], 0.95
        )

        self.assertEqual(
            saved["citizenSelectedCategory"],
            "garbage"
        )

        self.assertEqual(
            saved["priority"], "medium"
        )

        receipt = self.receipt_data()

        self.assertEqual(
            receipt["reportId"],
            report.id
        )

        self.assertIsNotNone(
            receipt["usedAt"]
        )

    def test_replay_is_rejected(self):
        first = self.report_reference()
        second = self.report_reference()

        self.submit(first)

        with self.assertRaises(
            InvalidPredictionReference
        ):
            self.submit(second)

        self.assertTrue(first.get().exists)
        self.assertFalse(second.get().exists)

    def test_new_service_reads_existing_receipt(self):
        new_client = create_client()

        try:
            new_store = FirestorePredictionReceipts(
                new_client
            )

            report = new_client.collection(
                "reports"
            ).document()

            self.submit(
                report,
                store=new_store
            )

            self.assertTrue(report.get().exists)

        finally:
            new_client.close()

    def test_failed_commit_does_not_consume_receipt(self):
        existing = self.report_reference()

        existing.create({
            "marker": "existing-document"
        })

        with self.assertRaises(AlreadyExists):
            self.submit(existing)

        self.assertIsNone(
            self.receipt_data()["usedAt"]
        )

        self.assertEqual(
            existing.get().to_dict(),
            {"marker": "existing-document"}
        )

        replacement = self.report_reference()

        self.submit(replacement)

        self.assertTrue(
            replacement.get().exists
        )

    def test_concurrent_consumption(self):
        barrier = Barrier(3)

        reports = [
            self.report_reference()
            for _ in range(3)
        ]

        def attempt(report):
            barrier.wait(timeout=10)

            try:
                self.submit(report)
                return True

            except InvalidPredictionReference:
                return False

        with ThreadPoolExecutor(
            max_workers=3
        ) as executor:
            results = list(
                executor.map(attempt, reports)
            )

        self.assertEqual(
            results.count(True), 1
        )

        self.assertEqual(
            sum(
                report.get().exists
                for report in reports
            ),
            1,
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)

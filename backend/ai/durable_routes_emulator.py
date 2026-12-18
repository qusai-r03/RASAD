"""Durable AI route integration tests.

Real local Auth and Firestore emulators.
Mocked Gemini provider. No production access.
"""

import io
import json
import os
import unittest
import urllib.request

from unittest.mock import patch
from uuid import uuid4

import firebase_admin

from firebase_admin import credentials

from fastapi import FastAPI
from fastapi.testclient import TestClient

from google.auth.credentials import AnonymousCredentials
from google.cloud import firestore

from PIL import Image

from backend.ai import routes

from backend.ai.firestore_receipts_emulator import (
    create_client,
)

from backend.ai.firestore_receipts import (
    FirestorePredictionReceipts,
    COLLECTION as RECEIPTS_COLLECTION,
)

from backend.ai.firestore_quota import (
    COLLECTION as QUOTA_COLLECTION,
    DOCUMENT as QUOTA_DOCUMENT,
)

from backend.ai.gemini_service import (
    AIProviderError,
)

from backend.ai.schemas import ModelPrediction


class EmulatorCredential(credentials.Base):

    def get_credential(self):
        return AnonymousCredentials()


class DurableRouteIntegrationTests(
    unittest.TestCase
):

    @classmethod
    def setUpClass(cls):
        if (
            os.environ.get(
                "FIREBASE_AUTH_EMULATOR_HOST"
            ) != "127.0.0.1:9099"
        ):
            raise RuntimeError(
                "Local Auth emulator required"
            )

        cls.db = create_client()

        cls.firebase_app = (
            firebase_admin.initialize_app(
                EmulatorCredential(),
                {"projectId": "demo-rasd"},
            )
        )

    @classmethod
    def tearDownClass(cls):
        firebase_admin.delete_app(
            cls.firebase_app
        )

        cls.db.close()

    def setUp(self):
        self.quota_ref = (
            self.db.collection(QUOTA_COLLECTION)
            .document(QUOTA_DOCUMENT)
        )

        self.quota_ref.delete()

        payload = json.dumps({
            "email":
                f"{uuid4().hex}@rasd.invalid",
            "password":
                "LocalTest123!",
            "returnSecureToken":
                True,
        }).encode()

        request = urllib.request.Request(
            "http://127.0.0.1:9099/"
            "identitytoolkit.googleapis.com/v1/"
            "accounts:signUp?key=demo-api-key",
            data=payload,
            headers={
                "Content-Type": "application/json"
            },
        )

        with urllib.request.urlopen(
            request,
            timeout=10
        ) as response:
            account = json.load(response)

        self.uid = account["localId"]
        self.token = account["idToken"]

        self.profile = (
            self.db.collection("citizens")
            .document(self.uid)
        )

        self.profile.set({
            "role": "citizen",
            "accountStatus": "active",
        })

        environment = patch.dict(
            os.environ,
            {
                "RASD_ENABLE_GEMINI_PREVIEW": "true",
                "RASD_AI_DURABLE_PREVIEW": "true",
            },
        )

        environment.start()
        self.addCleanup(environment.stop)

        provider = patch(
            "backend.ai.routes.predict_image",
            return_value=ModelPrediction(
                category="pothole",
                confidence=0.95,
                severity="high",
                explanation="Synthetic prediction",
            ),
        )

        self.provider = provider.start()

        self.addCleanup(provider.stop)

        app = FastAPI()
        app.include_router(routes.router)

        self.http = TestClient(app)

        self.addCleanup(self.http.close)

        buffer = io.BytesIO()

        Image.new(
            "RGB",
            (100, 100),
            color="gray",
        ).save(buffer, "PNG")

        self.image = buffer.getvalue()

    def send(self, image=None):
        return self.http.post(
            "/ai/predict",
            headers={
                "Authorization":
                    f"Bearer {self.token}",
            },
            files={
                "image": (
                    "synthetic.png",
                    self.image
                    if image is None
                    else image,
                    "image/png",
                )
            },
        )

    def quota_state(self):
        return (
            self.quota_ref.get().to_dict()
        )

    def test_prediction_and_durable_receipt(self):
        response = self.send()

        self.assertEqual(
            response.status_code,
            200,
            response.text
        )

        data = response.json()

        self.assertEqual(
            data["aiPredictedCategory"],
            "pothole"
        )

        self.assertEqual(
            data["aiConfidence"],
            0.95
        )

        self.assertEqual(
            data["predictionExpiresIn"],
            600
        )

        reference = data["predictionId"]

        store = FirestorePredictionReceipts(
            self.db
        )

        report = (
            self.db.collection("reports")
            .document()
        )

        @firestore.transactional
        def commit(transaction):
            return store.stage_report_creation(
                transaction,
                reference,
                self.uid,
                self.image,
                report,
                {
                    "reportId": report.id,
                    "citizenId": self.uid,
                    "citizenSelectedCategory":
                        "garbage",
                    "officialCategory": None,
                    "priority": "medium",
                },
            )

        commit(self.db.transaction())

        saved = report.get().to_dict()

        self.assertEqual(
            saved["aiPredictedCategory"],
            "pothole"
        )

        self.assertEqual(
            saved["citizenSelectedCategory"],
            "garbage"
        )

        self.assertEqual(
            saved["aiConfidence"],
            0.95
        )

        self.assertEqual(
            saved["priority"],
            "medium"
        )

        self.assertIsNone(
            self.quota_state()["lease"]
        )

        self.provider.assert_called_once()

    def test_quota_blocks_second_provider_request(self):
        self.assertEqual(
            self.send().status_code,
            200
        )

        second = self.send()

        self.assertEqual(
            second.status_code,
            429
        )

        self.assertGreater(
            int(second.headers["Retry-After"]),
            0
        )

        self.provider.assert_called_once()

        self.assertEqual(
            len(self.quota_state()["calls"]),
            1
        )

    def test_invalid_image_does_not_spend_quota(self):
        response = self.send(b"invalid-image")

        self.assertEqual(
            response.status_code,
            400
        )

        self.assertFalse(
            self.quota_ref.get().exists
        )

        self.provider.assert_not_called()

    def test_inactive_citizen_is_denied(self):
        self.profile.update({
            "accountStatus": "suspended"
        })

        self.assertEqual(
            self.send().status_code,
            403
        )

        self.provider.assert_not_called()

        self.assertFalse(
            self.quota_ref.get().exists
        )

    def test_provider_failure_consumes_quota(self):
        self.provider.side_effect = (
            AIProviderError("private details")
        )

        response = self.send()

        self.assertEqual(
            response.status_code,
            502
        )

        self.assertNotIn(
            "private details",
            response.text
        )

        self.assertEqual(
            len(self.quota_state()["calls"]),
            1
        )

        self.assertIsNone(
            self.quota_state()["lease"]
        )

        self.assertNotIn(
            "predictionId",
            response.json()
        )

    def test_corrupted_quota_blocks_provider(self):
        self.quota_ref.set({
            "version": 1,
            "calls": "invalid",
        })

        self.assertEqual(
            self.send().status_code,
            503
        )

        self.provider.assert_not_called()

    def test_receipt_failure_releases_lease(self):
        with patch.object(
            FirestorePredictionReceipts,
            "issue",
            side_effect=RuntimeError(
                "private details"
            ),
        ):
            response = self.send()

        self.assertEqual(
            response.status_code,
            503
        )

        self.assertNotIn(
            "private details",
            response.text
        )

        self.assertIsNone(
            self.quota_state()["lease"]
        )

        self.assertEqual(
            len(self.quota_state()["calls"]),
            1
        )

    def test_non_demo_project_is_blocked(self):
        with patch.dict(
            os.environ,
            {"GCLOUD_PROJECT": "production"},
        ):
            response = self.send()

        self.assertEqual(
            response.status_code,
            503
        )

        self.provider.assert_not_called()

        self.assertFalse(
            self.quota_ref.get().exists
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)

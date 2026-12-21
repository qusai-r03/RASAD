import io
import os
import unittest
from contextlib import contextmanager
from types import SimpleNamespace
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from PIL import Image

from backend.ai import routes
from backend.ai.gemini_service import (AIProviderError, AIConfigurationError,
    AIProviderQuotaError, AIProviderTimeoutError, AIProviderUnavailableError)
from backend.ai.schemas import ModelPrediction


class RouteTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(routes.router)
        self.http = TestClient(app)
        self.addCleanup(self.http.close)
        env = patch.dict(os.environ, {
            "RASD_ENABLE_GEMINI_PREVIEW": "true",
            "GCLOUD_PROJECT": "demo-rasd",
            "FIREBASE_AUTH_EMULATOR_HOST": "127.0.0.1:9099",
            "FIRESTORE_EMULATOR_HOST": "127.0.0.1:8080",
        }, clear=True)
        self.addCleanup(env.stop)
        env.start()
        for name in ("auth.verify_id_token", "firestore.client", "predict_image"):
            p = patch("backend.ai.routes." + name)
            value = p.start()
            self.addCleanup(p.stop)
            setattr(self, "client_db" if name == "firestore.client" else name.split(".")[-1], value)
        p = patch.object(routes, "quota", routes.PreviewQuota())
        p.start()
        self.addCleanup(p.stop)
        p = patch.object(routes, "receipts", routes.receipts.__class__())
        p.start()
        self.addCleanup(p.stop)
        self.verify_id_token.return_value = {"uid": "citizen-a"}
        self.snapshot = self.client_mock_snapshot()
        self.snapshot.exists = True
        self.snapshot.to_dict.return_value = {"role": "citizen", "accountStatus": "active"}
        self.predict_image.return_value = ModelPrediction(category="pothole", confidence=0.95,
            severity="medium", explanation="Visible depression")
        buffer = io.BytesIO()
        Image.new("RGB", (30, 30)).save(buffer, "PNG")
        self.image = buffer.getvalue()

    def client_mock_snapshot(self):
        return self.client_db.return_value.collection("citizens").document("citizen-a").get.return_value

    def send(self, data=None, mime="image/png", token=True):
        headers = {"Authorization": "Bearer test-token"} if token else {}
        return self.http.post("/ai/predict", headers=headers,
            files={"image": ("test.png", self.image if data is None else data, mime)})

    def test_success(self):
        result = self.send()
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json()["suggestedPriority"], "medium")
        self.assertEqual(result.json()["predictionExpiresIn"], 600)
        ref = result.json()["predictionId"]
        self.assertEqual(routes.receipts.resolve(ref, "citizen-a", self.image)
                         ["aiPredictedCategory"], "pothole")
        self.verify_id_token.assert_called_once_with("test-token", check_revoked=True)
        data, mime = self.predict_image.call_args.args
        self.assertEqual(mime, "image/jpeg")
        with Image.open(io.BytesIO(data)) as img:
            self.assertEqual(img.format, "JPEG")
            self.assertFalse(img.getexif())

    def test_disabled(self):
        with patch.dict(os.environ, {"RASD_ENABLE_GEMINI_PREVIEW": "false"}):
            self.assertEqual(self.send().status_code, 503)
        self.predict_image.assert_not_called()

    def test_wrong_project(self):
        with patch.dict(os.environ, {"GCLOUD_PROJECT": "production"}):
            self.assertEqual(self.send().status_code, 503)
        self.predict_image.assert_not_called()

    def test_missing_token(self):
        self.assertEqual(self.send(token=False).status_code, 401)
        self.predict_image.assert_not_called()

    def test_revoked_token(self):
        self.verify_id_token.side_effect = ValueError("revoked")
        self.assertEqual(self.send().status_code, 401)
        self.predict_image.assert_not_called()

    def test_inactive_or_wrong_role(self):
        for profile in ({"role": "employee", "accountStatus": "active"},
                        {"role": "citizen", "accountStatus": "suspended"}):
            self.snapshot.to_dict.return_value = profile
            self.assertEqual(self.send().status_code, 403)
        self.predict_image.assert_not_called()

    def test_invalid_image(self):
        self.assertEqual(self.send(b"invalid").status_code, 400)
        self.assertEqual(self.send(mime="image/jpeg").status_code, 400)
        self.predict_image.assert_not_called()

    def test_large_image(self):
        self.assertEqual(self.send(b"x" * (5 * 1024 * 1024 + 1)).status_code, 400)
        self.predict_image.assert_not_called()

    def test_provider_failure(self):
        self.predict_image.side_effect = AIProviderError("secret")
        result = self.send()
        self.assertEqual(result.status_code, 502)
        self.assertNotIn("secret", result.text)
        self.assertFalse(routes.quota.active)

    def test_missing_configuration(self):
        self.predict_image.side_effect = AIConfigurationError("secret")
        self.assertEqual(self.send().status_code, 503)

    def test_rate_limit(self):
        self.assertEqual(self.send().status_code, 200)
        limited = self.send()
        self.assertEqual(limited.status_code, 429)
        self.assertGreater(int(limited.headers["Retry-After"]), 0)
        self.predict_image.assert_called_once()

    def test_provider_quota(self):
        self.predict_image.side_effect = AIProviderQuotaError("sensitive")
        response = self.send()
        self.assertEqual(response.status_code, 429)
        self.assertNotIn("sensitive", response.text)
        self.assertFalse(routes.quota.active)

    def test_provider_timeout(self):
        self.predict_image.side_effect = AIProviderTimeoutError("sensitive")
        self.assertEqual(self.send().status_code, 504)
        self.assertFalse(routes.quota.active)

    def test_provider_unavailable(self):
        self.predict_image.side_effect = AIProviderUnavailableError("sensitive")
        self.assertEqual(self.send().status_code, 503)
        self.assertFalse(routes.quota.active)

    @contextmanager
    def hosted(self, *, overrides=None, app_project="rasd-5896e",
               db_project="rasd-5896e"):
        # Isolated safety checks: never use a real credential or database.
        environment = {
            "RASD_ENABLE_HOSTED_AI": "true",
            "GEMINI_API_KEY": "unit-test-only",
        }
        environment.update(overrides or {})
        app = SimpleNamespace(project_id=app_project)
        self.client_db.return_value.project = db_project
        with (
            patch.dict(os.environ, environment, clear=True),
            patch.object(routes.firebase_admin, "get_app", return_value=app),
            patch.object(routes, "FirestoreQuota") as quota_class,
            patch.object(routes, "FirestorePredictionReceipts") as receipt_class,
            patch.object(routes.quota, "reserve", side_effect=AssertionError("preview quota")),
            patch.object(routes.receipts, "issue", side_effect=AssertionError("preview receipt")),
        ):
            quota_store = quota_class.return_value
            quota_store.reserve.return_value = "test-lease"
            receipt_store = receipt_class.return_value
            receipt_store.issue.return_value = "test-reference"
            yield app, quota_class, receipt_class

    def test_hosted_uses_primary_app_and_durable_stores(self):
        with self.hosted() as (app, quota_class, receipt_class):
            result = self.send()
            self.assertEqual(result.status_code, 200, result.text)
            self.assertEqual(result.json()["predictionId"], "test-reference")
            self.verify_id_token.assert_called_once_with(
                "test-token", check_revoked=True, app=app)
            self.client_db.assert_called_once_with(app=app)
            quota_class.assert_called_once_with(self.client_db.return_value)
            receipt_class.assert_called_once_with(self.client_db.return_value)
            quota_class.return_value.reserve.assert_called_once_with("citizen-a")
            quota_class.return_value.release.assert_called_once_with("test-lease")
            receipt_class.return_value.issue.assert_called_once_with(
                "citizen-a", self.image, self.predict_image.return_value)

    def test_hosted_rejects_mixed_configuration(self):
        for overrides in [
            {"RASD_ENABLE_GEMINI_PREVIEW": "true"},
            {"RASD_AI_DURABLE_PREVIEW": "true"},
            {"FIRESTORE_EMULATOR_HOST": "127.0.0.1:8080"},
            {"FIREBASE_AUTH_EMULATOR_HOST": "127.0.0.1:9099"},
            {"GCLOUD_PROJECT": "demo-rasd"},
            {"GOOGLE_CLOUD_PROJECT": "rasd-government-simulation"},
            {"GEMINI_API_KEY": ""},
        ]:
            with self.subTest(overrides=overrides), self.hosted(overrides=overrides):
                self.assertEqual(self.send().status_code, 503)
        self.predict_image.assert_not_called()
        self.verify_id_token.assert_not_called()
        self.client_db.assert_not_called()

    def test_hosted_rejects_wrong_app_or_database_project(self):
        with self.hosted(app_project="rasd-government-simulation"):
            self.assertEqual(self.send().status_code, 503)
            self.client_db.assert_not_called()
        with self.hosted(db_project="demo-rasd"):
            self.assertEqual(self.send().status_code, 503)
        self.predict_image.assert_not_called()
        self.verify_id_token.assert_not_called()

    def test_hosted_rejects_inactive_citizen_before_quota(self):
        self.snapshot.to_dict.return_value = {
            "role": "citizen", "accountStatus": "suspended",
        }
        with self.hosted() as (_, quota_class, receipt_class):
            self.assertEqual(self.send().status_code, 403)
            quota_class.assert_not_called()
            receipt_class.assert_not_called()
        self.predict_image.assert_not_called()

    def test_hosted_quota_failure_never_falls_back(self):
        with self.hosted() as (_, quota_class, receipt_class):
            quota_class.return_value.reserve.side_effect = RuntimeError("private")
            result = self.send()
            self.assertEqual(result.status_code, 503)
            self.assertNotIn("private", result.text)
            receipt_class.return_value.issue.assert_not_called()
        self.predict_image.assert_not_called()

    def test_hosted_receipt_failure_never_returns_untrusted_prediction(self):
        with self.hosted() as (_, quota_class, receipt_class):
            receipt_class.return_value.issue.side_effect = RuntimeError("private")
            result = self.send()
            self.assertEqual(result.status_code, 503)
            self.assertNotIn("predictionId", result.json())
            self.assertNotIn("private", result.text)
            quota_class.return_value.release.assert_called_once_with("test-lease")
        self.predict_image.assert_called_once()

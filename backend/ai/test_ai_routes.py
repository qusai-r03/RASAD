import io
import os
import unittest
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

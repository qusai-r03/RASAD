
import os
import io

from PIL import Image
import unittest
from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.geography.service import (
    AmbiguousLocationError,
    GeographicAssignment,
    GeographicConfigurationError,
    UnsupportedLocationError,
)
from backend.reports.routes import router


def valid_report_jpeg():
    buffer = io.BytesIO()

    Image.new(
        "RGB",
        (32, 32),
        (30, 100, 180),
    ).save(buffer, format="JPEG")

    return buffer.getvalue()


class ReportCreationTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.client = TestClient(app)

        self.patchers = [
            patch(
                "backend.reports.routes.auth.verify_id_token",
                return_value={"uid": "test-citizen"},
            ),
            patch("backend.reports.routes.firestore.client"),
            patch("backend.reports.routes.get_geographic_service"),
            patch("backend.reports.routes.cloudinary.config"),
            patch("backend.reports.routes.cloudinary.uploader.upload"),
            patch("backend.reports.routes.cloudinary.uploader.destroy"),
            patch.dict(
                os.environ,
                {
                    "CLOUDINARY_CLOUD_NAME": "test-cloud",
                    "CLOUDINARY_API_KEY": "test-key",
                    "CLOUDINARY_API_SECRET": "test-secret",
                },
            ),
        ]

        results = []

        for patcher in self.patchers:
            results.append(patcher.start())
            self.addCleanup(patcher.stop)

        (
            self.verify_token,
            self.firestore_client,
            self.geographic_service_factory,
            self.cloudinary_config,
            self.upload_image,
            self.destroy_image,
            _,
        ) = results

        # Firestore database mock.
        self.db = MagicMock()
        self.firestore_client.return_value = self.db

        # Citizen document reference and snapshot.
        self.citizen_document = MagicMock()
        self.citizen_snapshot = MagicMock()

        self.citizen_snapshot.exists = True
        self.citizen_snapshot.to_dict.return_value = {
            "role": "citizen",
            "accountStatus": "active",
        }

        self.citizen_document.get.return_value = (
            self.citizen_snapshot
        )

        citizen_collection = MagicMock()
        citizen_collection.document.return_value = (
            self.citizen_document
        )

        # Report document reference.
        self.report_document = MagicMock()
        self.report_document.id = "test-report-001"

        reports_collection = MagicMock()
        reports_collection.document.return_value = (
            self.report_document
        )

        def collection(name):
            if name == "citizens":
                return citizen_collection
            if name == "reports":
                return reports_collection

            raise AssertionError(
                f"Unexpected collection: {name}"
            )

        self.db.collection.side_effect = collection

        # Geographic assignment mock.
        self.geographic_service = MagicMock()

        self.geographic_service.resolve.return_value = (
            GeographicAssignment(
                city_id="amman",
                city_name="عمّان",
                area_id="jubaiha",
                area_name="الجبيهة",
            )
        )

        self.geographic_service_factory.return_value = (
            self.geographic_service
        )

        # Cloudinary upload mock.
        self.upload_image.return_value = {
            "secure_url": "https://example.com/test-image.jpg",
            "public_id": "test-report-001",
        }

    def submit(self, **overrides):
        data = {
            "category": "pothole",
            "description": "Damaged road",
            "latitude": "0.5",
            "longitude": "0.5",
        }

        data.update(overrides)

        return self.client.post(
            "/reports/",
            data=data,
            files={
                "image": (
                    "test.jpg",
                    valid_report_jpeg(),
                    "image/jpeg",
                ),
            },
            headers={
                "Authorization": "Bearer test-token",
            },
        )

    def saved_report(self):
        self.report_document.set.assert_called_once()
        return self.report_document.set.call_args.args[0]

    def test_unknown_categories_rejected_before_upload(self):
        for category in ("unknown", "Roads", "unsupported", "   "):
            for extra in ({}, {"predictionId": "a" * 43}):
                with self.subTest(category=category, prediction=bool(extra)):
                    self.assertEqual(self.submit(category=category, **extra).status_code, 400)
        self.geographic_service_factory.assert_not_called()
        self.upload_image.assert_not_called()

    def test_legacy_categories_are_manual_only(self):
        for category in ("street_light", "water_leak"):
            with self.subTest(category=category):
                self.assertEqual(self.submit(category=category).status_code, 200)
                response = self.submit(category=category, predictionId="a" * 43)
                self.assertEqual(response.status_code, 400)
        self.assertEqual(self.upload_image.call_count, 2)

    def test_full_prediction_record_for_all_citizen_selections(self):
        from datetime import datetime, timedelta, timezone
        from backend.ai.firestore_receipts import image_digest

        previous = self.db.collection.side_effect
        receipts = MagicMock()
        self.db.collection.side_effect = lambda name: (
            receipts if name == "aiPredictionReceipts" else previous(name)
        )
        receipt = receipts.document.return_value
        receipt.get.return_value.to_dict.return_value = {
            "citizenId": "test-citizen",
            "imageDigest": image_digest(valid_report_jpeg()),
            "usedAt": None, "reportId": None,
            "expiresAt": datetime.now(timezone.utc) + timedelta(minutes=5),
            "prediction": {"category": "garbage", "severity": "high", "confidence": 0.91},
        }
        self.report_document.path = "reports/test-report-001"
        # Run the transaction body with an isolated mock transaction.
        with patch("backend.reports.prediction_submission.firestore.transactional",
                   side_effect=lambda function: function):
            for selected in ("garbage", "pothole", "stray_dogs", "damaged_sidewalk"):
                with self.subTest(selected=selected):
                    tx = MagicMock()
                    self.db.transaction.return_value = tx
                    result = self.submit(category=selected, predictionId="a"*43,
                                         aiPredictedCategory="pothole", aiConfidence="1",
                                         officialCategory="stray_dogs", priority="low")
                    self.assertEqual(result.status_code, 200, result.text)
                    tx.create.assert_called_once()
                    tx.update.assert_called_once()
                    saved = tx.create.call_args.args[1]
                    expected = {
                        "reportId": "test-report-001", "citizenId": "test-citizen",
                        "imageUrl": "https://example.com/test-image.jpg",
                        "cityId": "amman", "areaId": "jubaiha",
                        "category": selected, "citizenSelectedCategory": selected,
                        "aiPredictedCategory": "garbage", "aiConfidence": 0.91,
                        "aiSeverity": "high", "suggestedPriority": "high",
                        "officialCategory": None, "priority": "medium",
                        "reviewStatus": "awaiting_review", "status": "pending",
                        "description": "Damaged road", "latitude": 0.5, "longitude": 0.5,
                    }
                    for key, value in expected.items():
                        self.assertEqual(saved[key], value, key)
                    self.assertIn("createdAt", saved)
                    self.assertEqual(tx.update.call_args.args[1]["reportId"], saved["reportId"])
                    self.assertNotIn("predictionId", saved)
        self.report_document.set.assert_not_called()

    def test_manual_submission_ignores_forged_ai_fields(self):
        response = self.submit(aiPredictedCategory="garbage", aiConfidence="1",
                               suggestedPriority="high", officialCategory="garbage")
        self.assertEqual(response.status_code, 200)
        data = self.saved_report()
        self.assertIsNone(data["aiPredictedCategory"])
        self.assertIsNone(data["officialCategory"])
        self.assertNotIn("aiConfidence", data)
        self.assertNotIn("suggestedPriority", data)

    def test_invalid_reference_stops_before_upload(self):
        response = self.submit(predictionId="!" * 43)
        self.assertEqual(response.status_code, 409)
        self.upload_image.assert_not_called()
        self.geographic_service_factory.assert_not_called()

    @patch("backend.reports.routes.PredictionSubmission")
    def test_prediction_uses_transaction_path(self, cls):
        prediction = cls.return_value
        prediction.prior_result.return_value = None
        prediction.save.return_value = None
        response = self.submit(predictionId="a" * 43)
        self.assertEqual(response.status_code, 200, response.text)
        self.assertEqual(cls.call_args.args[1:4], ("a" * 43, "test-citizen", valid_report_jpeg()))
        prediction.save.assert_called_once()
        self.report_document.set.assert_not_called()

    @patch("backend.reports.routes.PredictionSubmission")
    def test_lost_response_retry_skips_second_upload(self, cls):
        cls.return_value.prior_result.return_value = {"reportId": "prior"}
        response = self.submit(predictionId="a" * 43)
        self.assertEqual(response.json()["reportId"], "prior")
        self.upload_image.assert_not_called()
        self.report_document.set.assert_not_called()

    def test_successful_report_creation(self):
        response = self.submit()

        self.assertEqual(
            response.status_code, 200, response.text
        )

        body = response.json()

        self.assertTrue(body["success"])
        self.assertEqual(
            body["reportId"], "test-report-001"
        )
        self.assertEqual(body["cityId"], "amman")
        self.assertEqual(body["cityName"], "عمّان")
        self.assertEqual(body["areaId"], "jubaiha")
        self.assertEqual(body["areaName"], "الجبيهة")

        saved = self.saved_report()

        self.assertEqual(saved["cityId"], "amman")
        self.assertEqual(saved["cityName"], "عمّان")
        self.assertEqual(saved["areaId"], "jubaiha")
        self.assertEqual(saved["areaName"], "الجبيهة")
        self.assertEqual(
            saved["citizenId"], "test-citizen"
        )
        self.assertEqual(saved["status"], "pending")
        self.assertEqual(saved["category"], "pothole")

        self.assertNotIn("municipalityId", saved)
        self.assertNotIn("municipalityId", body)

        self.geographic_service.resolve.assert_called_once_with(
            latitude=0.5,
            longitude=0.5,
        )

        self.upload_image.assert_called_once()

    def test_known_city_unknown_area(self):
        self.geographic_service.resolve.return_value = (
            GeographicAssignment(
                city_id="amman",
                city_name="عمّان",
                area_id=None,
                area_name=None,
            )
        )

        response = self.submit()

        self.assertEqual(
            response.status_code, 200, response.text
        )

        saved = self.saved_report()
        body = response.json()

        self.assertEqual(saved["cityId"], "amman")
        self.assertEqual(saved["cityName"], "عمّان")
        self.assertIsNone(saved["areaId"])
        self.assertIsNone(saved["areaName"])

        self.assertIsNone(body["areaId"])
        self.assertIsNone(body["areaName"])

    def test_client_cannot_override_geography(self):
        response = self.submit(
            cityId="irbid",
            cityName="إربد",
            areaId="fake-area",
            areaName="Fake Area",
            municipalityId="old-value",
        )

        self.assertEqual(response.status_code, 200)

        saved = self.saved_report()

        self.assertEqual(saved["cityId"], "amman")
        self.assertEqual(saved["cityName"], "عمّان")
        self.assertEqual(saved["areaId"], "jubaiha")
        self.assertEqual(saved["areaName"], "الجبيهة")
        self.assertNotIn("municipalityId", saved)

    def test_invalid_coordinates(self):
        response = self.submit(latitude="91")

        self.assertEqual(response.status_code, 400)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_missing_coordinates(self):
        response = self.submit(latitude="")

        self.assertEqual(response.status_code, 422)
        self.report_document.set.assert_not_called()

    def test_unsupported_city(self):
        self.geographic_service.resolve.side_effect = (
            UnsupportedLocationError(
                "Outside supported cities"
            )
        )

        response = self.submit()

        self.assertEqual(response.status_code, 422)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_unsupported_city_diagnostic(self):
        detail = "تعذر تحديد اسم المدينة أو البلدة من خدمة الخرائط."
        self.geographic_service.resolve.side_effect = UnsupportedLocationError(
            "Unknown locality", public_detail=detail
        )
        response = self.submit()
        self.assertEqual(response.status_code, 422)
        self.assertEqual(response.json()["detail"], detail)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_ambiguous_location(self):
        self.geographic_service.resolve.side_effect = (
            AmbiguousLocationError(
                "Overlapping city boundaries"
            )
        )

        response = self.submit()

        self.assertEqual(response.status_code, 422)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_missing_geographic_configuration(self):
        self.geographic_service_factory.side_effect = (
            GeographicConfigurationError(
                "Missing GeoJSON"
            )
        )

        response = self.submit()

        self.assertEqual(response.status_code, 503)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_invalid_firebase_token(self):
        self.verify_token.side_effect = ValueError(
            "Invalid token"
        )

        response = self.submit()

        self.assertEqual(response.status_code, 401)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_inactive_citizen_cannot_submit(self):
        self.citizen_snapshot.to_dict.return_value = {
            "role": "citizen",
            "accountStatus": "suspended",
        }

        response = self.submit()

        self.assertEqual(response.status_code, 403)
        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    def test_cloudinary_failure(self):
        self.upload_image.side_effect = RuntimeError(
            "Cloudinary unavailable"
        )

        response = self.submit()

        self.assertEqual(response.status_code, 502)
        self.report_document.set.assert_not_called()

    def test_lost_manual_save_response_keeps_committed_image(self):
        self.report_document.set.side_effect = TimeoutError()
        self.report_document.get.return_value.to_dict.side_effect = (
            lambda: self.report_document.set.call_args.args[0]
        )
        result = self.submit()
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json()["reportId"], "test-report-001")
        self.destroy_image.assert_not_called()

    def test_uncertain_manual_save_keeps_image(self):
        self.report_document.set.side_effect = TimeoutError()
        self.report_document.get.side_effect = TimeoutError()
        self.assertEqual(self.submit().status_code, 503)
        self.destroy_image.assert_not_called()

    def test_firestore_failure_cleans_up_image(self):
        from google.api_core.exceptions import Forbidden
        self.report_document.set.side_effect = Forbidden("Write refused")

        response = self.submit()

        self.assertEqual(response.status_code, 500)

        self.destroy_image.assert_called_once_with(
            "test-report-001",
            resource_type="image",
        )


if __name__ == "__main__":
    unittest.main()

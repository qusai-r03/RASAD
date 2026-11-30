
import os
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


class ReportCreationTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.client = TestClient(app)

        # Mock external services. No production connections.
        self.patchers = [
            patch(
                "backend.reports.routes.auth.verify_id_token",
                return_value={"uid": "test-citizen"},
            ),
            patch(
                "backend.reports.routes.firestore.client"
            ),
            patch(
                "backend.reports.routes.get_geographic_service"
            ),
            patch(
                "backend.reports.routes.cloudinary.config"
            ),
            patch(
                "backend.reports.routes.cloudinary.uploader.upload"
            ),
            patch(
                "backend.reports.routes.cloudinary.uploader.destroy"
            ),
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

        # -----------------------------------------
        # Mock Firestore database
        # -----------------------------------------

        self.db = MagicMock()
        self.firestore_client.return_value = self.db

        # Citizen document reference.
        self.citizen_document = MagicMock()

        # Citizen document snapshot returned by .get().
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

        # Return the correct collection.
        def collection(name):
            if name == "citizens":
                return citizen_collection

            if name == "reports":
                return reports_collection

            raise AssertionError(
                f"Unexpected Firestore collection: {name}"
            )

        self.db.collection.side_effect = collection

        # -----------------------------------------
        # Mock geographic assignment
        # -----------------------------------------

        self.geographic_service = MagicMock()

        self.geographic_service.resolve.return_value = (
            GeographicAssignment(
                municipality_id="amman",
                area_id="test-area",
                area_name="Test Area",
            )
        )

        self.geographic_service_factory.return_value = (
            self.geographic_service
        )

        # -----------------------------------------
        # Mock Cloudinary upload
        # -----------------------------------------

        self.upload_image.return_value = {
            "secure_url": "https://example.com/test-image.jpg",
            "public_id": "test-report-001",
        }

    # -----------------------------------------
    # Helper: Submit a fictional report
    # -----------------------------------------

    def submit(self, **overrides):
        data = {
            "category": "Roads",
            "description": "Test damaged road",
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
                    b"fake-image-content",
                    "image/jpeg",
                ),
            },
            headers={
                "Authorization": "Bearer test-token",
            },
        )

    # -----------------------------------------
    # Test 1: Successful report creation
    # -----------------------------------------

    def test_successful_report_creation(self):
        response = self.submit()

        self.assertEqual(response.status_code, 200)

        body = response.json()

        self.assertTrue(body["success"])
        self.assertEqual(
            body["reportId"],
            "test-report-001",
        )
        self.assertEqual(
            body["municipalityId"],
            "amman",
        )
        self.assertEqual(
            body["areaId"],
            "test-area",
        )
        self.assertEqual(
            body["areaName"],
            "Test Area",
        )

        self.report_document.set.assert_called_once()

        saved = self.report_document.set.call_args.args[0]

        self.assertEqual(
            saved["municipalityId"],
            "amman",
        )
        self.assertEqual(
            saved["areaId"],
            "test-area",
        )
        self.assertEqual(
            saved["areaName"],
            "Test Area",
        )
        self.assertEqual(
            saved["citizenId"],
            "test-citizen",
        )
        self.assertEqual(
            saved["status"],
            "pending",
        )
        self.assertEqual(
            saved["category"],
            "Roads",
        )
        self.assertEqual(
            saved["latitude"],
            0.5,
        )
        self.assertEqual(
            saved["longitude"],
            0.5,
        )

        self.geographic_service.resolve.assert_called_once_with(
            latitude=0.5,
            longitude=0.5,
        )

        self.upload_image.assert_called_once()

    # -----------------------------------------
    # Test 2: Citizens cannot override IDs
    # -----------------------------------------

    def test_client_cannot_override_geographic_fields(self):
        response = self.submit(
            municipalityId="irbid",
            areaId="fake-area",
            areaName="Fake Area",
        )

        self.assertEqual(response.status_code, 200)

        saved = self.report_document.set.call_args.args[0]

        self.assertEqual(
            saved["municipalityId"],
            "amman",
        )
        self.assertEqual(
            saved["areaId"],
            "test-area",
        )
        self.assertEqual(
            saved["areaName"],
            "Test Area",
        )

    # -----------------------------------------
    # Test 3: Invalid coordinates
    # -----------------------------------------

    def test_invalid_coordinates(self):
        response = self.submit(
            latitude="91",
        )

        self.assertEqual(response.status_code, 400)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 4: Missing coordinates
    # -----------------------------------------

    def test_missing_coordinates(self):
        response = self.submit(
            latitude="",
        )

        self.assertEqual(response.status_code, 422)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 5: Unsupported location
    # -----------------------------------------

    def test_unsupported_location(self):
        self.geographic_service.resolve.side_effect = (
            UnsupportedLocationError(
                "Outside supported boundaries"
            )
        )

        response = self.submit()

        self.assertEqual(response.status_code, 422)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 6: Ambiguous location
    # -----------------------------------------

    def test_ambiguous_location(self):
        self.geographic_service.resolve.side_effect = (
            AmbiguousLocationError(
                "Overlapping geographic areas"
            )
        )

        response = self.submit()

        self.assertEqual(response.status_code, 422)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 7: Missing geographic configuration
    # -----------------------------------------

    def test_missing_geographic_configuration(self):
        self.geographic_service_factory.side_effect = (
            GeographicConfigurationError(
                "Missing approved GeoJSON"
            )
        )

        response = self.submit()

        self.assertEqual(response.status_code, 503)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 8: Invalid Firebase token
    # -----------------------------------------

    def test_invalid_firebase_token(self):
        self.verify_token.side_effect = ValueError(
            "Invalid Firebase token"
        )

        response = self.submit()

        self.assertEqual(response.status_code, 401)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 9: Inactive citizen
    # -----------------------------------------

    def test_inactive_citizen_cannot_submit(self):
        self.citizen_snapshot.to_dict.return_value = {
            "role": "citizen",
            "accountStatus": "suspended",
        }

        response = self.submit()

        self.assertEqual(response.status_code, 403)

        self.report_document.set.assert_not_called()
        self.upload_image.assert_not_called()

    # -----------------------------------------
    # Test 10: Cloudinary failure
    # -----------------------------------------

    def test_cloudinary_failure(self):
        self.upload_image.side_effect = RuntimeError(
            "Cloudinary unavailable"
        )

        response = self.submit()

        self.assertEqual(response.status_code, 502)

        self.report_document.set.assert_not_called()

    # -----------------------------------------
    # Test 11: Firestore failure and cleanup
    # -----------------------------------------

    def test_firestore_failure_cleans_up_image(self):
        self.report_document.set.side_effect = RuntimeError(
            "Firestore unavailable"
        )

        response = self.submit()

        self.assertEqual(response.status_code, 500)

        self.destroy_image.assert_called_once_with(
            "test-report-001",
            resource_type="image",
        )


if __name__ == "__main__":
    unittest.main()

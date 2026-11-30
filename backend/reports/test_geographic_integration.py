
import json
import tempfile
import unittest
from pathlib import Path

from backend.geography.service import GeographicAssignmentService
from backend.reports import test_routes as report_test_module


def make_area(municipality_id, area_id, area_name, x1, x2):
    """Create a synthetic geographic area, not a real boundary."""
    return {
        "type": "Feature",
        "properties": {
            "municipalityId": municipality_id,
            "areaId": area_id,
            "areaName": area_name,
        },
        "geometry": {
            "type": "Polygon",
            "coordinates": [[
                [x1, 0],
                [x2, 0],
                [x2, 1],
                [x1, 1],
                [x1, 0],
            ]],
        },
    }


class GeographicReportIntegrationTests(unittest.TestCase):

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)

        geojson_path = Path(self.temp.name) / "test_areas.geojson"

        geojson_path.write_text(
            json.dumps({
                "type": "FeatureCollection",
                "features": [
                    make_area(
                        "amman", "amman-a", "Test Area A", 0, 1
                    ),
                    make_area(
                        "amman", "amman-b", "Test Area B", 1, 2
                    ),
                    make_area(
                        "irbid", "irbid-a", "Test Area C", 3, 4
                    ),
                ],
            }),
            encoding="utf-8",
        )

        self.real_resolver = GeographicAssignmentService(
            geojson_path
        )

        # Reuse mocked Firebase, Firestore and Cloudinary.
        # Access TestCase through the module to prevent
        # unittest from collecting it a second time.
        self.api = report_test_module.ReportCreationTests(
            "test_successful_report_creation"
        )
        self.api.setUp()
        self.addCleanup(self.api.doCleanups)

        # Replace mocked geographic resolver with Shapely.
        self.api.geographic_service_factory.return_value = (
            self.real_resolver
        )

    def assert_assignment(
        self,
        latitude,
        longitude,
        expected_municipality,
        expected_area,
    ):
        response = self.api.submit(
            latitude=str(latitude),
            longitude=str(longitude),
        )

        self.assertEqual(
            response.status_code,
            200,
            response.text,
        )

        saved = self.api.report_document.set.call_args.args[0]

        self.assertEqual(
            saved["municipalityId"],
            expected_municipality,
        )
        self.assertEqual(
            saved["areaId"],
            expected_area,
        )

    def test_first_amman_area(self):
        self.assert_assignment(
            0.5, 0.5, "amman", "amman-a"
        )

    def test_second_amman_area(self):
        self.assert_assignment(
            0.5, 1.5, "amman", "amman-b"
        )

    def test_irbid_area(self):
        self.assert_assignment(
            0.5, 3.5, "irbid", "irbid-a"
        )

    def test_unsupported_location_does_not_upload(self):
        response = self.api.submit(
            latitude="5",
            longitude="5",
        )

        self.assertEqual(response.status_code, 422)
        self.api.report_document.set.assert_not_called()
        self.api.upload_image.assert_not_called()

    def test_shared_boundary_is_not_assigned(self):
        response = self.api.submit(
            latitude="0.5",
            longitude="1.0",
        )

        self.assertEqual(response.status_code, 422)
        self.api.report_document.set.assert_not_called()


if __name__ == "__main__":
    unittest.main()

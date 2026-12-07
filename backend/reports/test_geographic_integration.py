
import json
import tempfile
import unittest
from pathlib import Path

from backend.geography.service import GeographicAssignmentService
from backend.reports import test_routes as report_test_module


def polygon(x1, y1, x2, y2):
    """Synthetic rectangular polygon for testing."""
    return {
        "type": "Polygon",
        "coordinates": [[
            [x1, y1],
            [x2, y1],
            [x2, y2],
            [x1, y2],
            [x1, y1],
        ]],
    }


def city_feature(city_id, city_name, bounds):
    return {
        "type": "Feature",
        "properties": {
            "featureType": "city",
            "cityId": city_id,
            "cityName": city_name,
        },
        "geometry": polygon(*bounds),
    }


def area_feature(
    city_id,
    city_name,
    area_id,
    area_name,
    bounds,
):
    return {
        "type": "Feature",
        "properties": {
            "featureType": "area",
            "cityId": city_id,
            "cityName": city_name,
            "areaId": area_id,
            "areaName": area_name,
        },
        "geometry": polygon(*bounds),
    }


class GeographicReportIntegrationTests(unittest.TestCase):

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)

        self.geojson_path = (
            Path(self.temp.name) / "test_cities.geojson"
        )

        # These are fictional coordinates, not actual
        # boundaries for Amman, Irbid, or any other city.
        features = [
            city_feature(
                "amman",
                "عمّان",
                (0, 0, 4, 4),
            ),
            city_feature(
                "irbid",
                "إربد",
                (5, 0, 9, 4),
            ),
            area_feature(
                "amman",
                "عمّان",
                "jubaiha",
                "الجبيهة",
                (0, 0, 2, 2),
            ),
            area_feature(
                "amman",
                "عمّان",
                "sweileh",
                "صويلح",
                (2, 0, 4, 2),
            ),
            area_feature(
                "irbid",
                "إربد",
                "irbid-center",
                "وسط إربد",
                (5, 0, 7, 2),
            ),
        ]

        self.geojson_path.write_text(
            json.dumps({
                "type": "FeatureCollection",
                "features": features,
            }, ensure_ascii=False),
            encoding="utf-8",
        )

        # Use the actual Shapely geographic resolver.
        self.real_resolver = GeographicAssignmentService(
            self.geojson_path
        )

        # Reuse existing mocked Firebase, Firestore,
        # and Cloudinary API test setup.
        self.api = report_test_module.ReportCreationTests(
            "test_successful_report_creation"
        )
        self.api.setUp()
        self.addCleanup(self.api.doCleanups)

        # Replace only the mocked geographic resolver.
        self.api.geographic_service_factory.return_value = (
            self.real_resolver
        )

    def assert_assignment(
        self,
        latitude,
        longitude,
        expected_city_id,
        expected_city_name,
        expected_area_id,
        expected_area_name,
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

        body = response.json()

        # Verify the HTTP response.
        self.assertEqual(
            body["cityId"],
            expected_city_id,
        )
        self.assertEqual(
            body["cityName"],
            expected_city_name,
        )
        self.assertEqual(
            body["areaId"],
            expected_area_id,
        )
        self.assertEqual(
            body["areaName"],
            expected_area_name,
        )

        # Verify the document submitted to Firestore.
        self.api.report_document.set.assert_called_once()

        saved = (
            self.api.report_document.set.call_args.args[0]
        )

        self.assertEqual(
            saved["cityId"],
            expected_city_id,
        )
        self.assertEqual(
            saved["cityName"],
            expected_city_name,
        )
        self.assertEqual(
            saved["areaId"],
            expected_area_id,
        )
        self.assertEqual(
            saved["areaName"],
            expected_area_name,
        )

        # Old municipality-based field must not be saved.
        self.assertNotIn("municipalityId", saved)

    def test_amman_jubaiha(self):
        self.assert_assignment(
            latitude=1,
            longitude=1,
            expected_city_id="amman",
            expected_city_name="عمّان",
            expected_area_id="jubaiha",
            expected_area_name="الجبيهة",
        )

    def test_amman_sweileh(self):
        self.assert_assignment(
            latitude=1,
            longitude=3,
            expected_city_id="amman",
            expected_city_name="عمّان",
            expected_area_id="sweileh",
            expected_area_name="صويلح",
        )

    def test_irbid_center(self):
        self.assert_assignment(
            latitude=1,
            longitude=6,
            expected_city_id="irbid",
            expected_city_name="إربد",
            expected_area_id="irbid-center",
            expected_area_name="وسط إربد",
        )

    def test_known_city_unknown_area(self):
        # Inside fictional Amman city polygon,
        # outside every defined area polygon.
        self.assert_assignment(
            latitude=3,
            longitude=3,
            expected_city_id="amman",
            expected_city_name="عمّان",
            expected_area_id=None,
            expected_area_name=None,
        )

    def test_shared_area_boundary(self):
        # The boundary between two areas is not
        # assigned to either area.
        # The city itself is still known.
        self.assert_assignment(
            latitude=1,
            longitude=2,
            expected_city_id="amman",
            expected_city_name="عمّان",
            expected_area_id=None,
            expected_area_name=None,
        )

    def test_unsupported_city_does_not_save(self):
        response = self.api.submit(
            latitude="10",
            longitude="10",
        )

        self.assertEqual(
            response.status_code,
            422,
            response.text,
        )

        self.api.report_document.set.assert_not_called()
        self.api.upload_image.assert_not_called()


if __name__ == "__main__":
    unittest.main()

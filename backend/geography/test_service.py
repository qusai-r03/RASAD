
import json
import tempfile
import unittest
from pathlib import Path

from backend.geography.service import (
    AmbiguousLocationError,
    GeographicAssignmentService,
    GeographicConfigurationError,
    InvalidCoordinatesError,
    UnsupportedLocationError,
)


def polygon(x1, y1, x2, y2):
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


class GeographicAssignmentTests(unittest.TestCase):

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)

        self.path = Path(self.temp.name) / "areas.geojson"

        self.features = [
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

        self.save_features(self.features)
        self.service = GeographicAssignmentService(
            self.path
        )

    def save_features(self, features):
        self.path.write_text(
            json.dumps({
                "type": "FeatureCollection",
                "features": features,
            }),
            encoding="utf-8",
        )

    def test_first_amman_area(self):
        result = self.service.resolve(1, 1)

        self.assertEqual(result.city_id, "amman")
        self.assertEqual(result.city_name, "عمّان")
        self.assertEqual(result.area_id, "jubaiha")
        self.assertEqual(result.area_name, "الجبيهة")

    def test_second_amman_area(self):
        result = self.service.resolve(1, 3)

        self.assertEqual(result.city_id, "amman")
        self.assertEqual(result.area_id, "sweileh")

    def test_different_city(self):
        result = self.service.resolve(1, 6)

        self.assertEqual(result.city_id, "irbid")
        self.assertEqual(result.city_name, "إربد")
        self.assertEqual(
            result.area_id,
            "irbid-center",
        )

    def test_known_city_unknown_area(self):
        result = self.service.resolve(3, 3)

        self.assertEqual(result.city_id, "amman")
        self.assertEqual(result.city_name, "عمّان")
        self.assertIsNone(result.area_id)
        self.assertIsNone(result.area_name)

    def test_firestore_field_names(self):
        result = self.service.resolve(1, 1)

        self.assertEqual(
            result.to_firestore_fields(),
            {
                "cityId": "amman",
                "cityName": "عمّان",
                "areaId": "jubaiha",
                "areaName": "الجبيهة",
            },
        )

    def test_unknown_area_firestore_nulls(self):
        result = self.service.resolve(3, 3)

        self.assertEqual(
            result.to_firestore_fields(),
            {
                "cityId": "amman",
                "cityName": "عمّان",
                "areaId": None,
                "areaName": None,
            },
        )

    def test_unsupported_city(self):
        with self.assertRaises(
            UnsupportedLocationError
        ):
            self.service.resolve(10, 10)

    def test_invalid_coordinates(self):
        for lat, lon in [
            (91, 0),
            (0, 181),
            (float("nan"), 0),
            (float("inf"), 0),
            (True, 1),
        ]:
            with self.subTest(lat=lat, lon=lon):
                with self.assertRaises(
                    InvalidCoordinatesError
                ):
                    self.service.resolve(lat, lon)

    def test_duplicate_city_rejected(self):
        features = self.features + [
            city_feature(
                "amman",
                "عمّان",
                (10, 10, 12, 12),
            ),
        ]

        self.save_features(features)

        with self.assertRaises(
            GeographicConfigurationError
        ):
            GeographicAssignmentService(self.path)

    def test_duplicate_area_rejected(self):
        features = self.features + [
            area_feature(
                "amman",
                "عمّان",
                "jubaiha",
                "الجبيهة الثانية",
                (0, 2, 2, 4),
            ),
        ]

        self.save_features(features)

        with self.assertRaises(
            GeographicConfigurationError
        ):
            GeographicAssignmentService(self.path)

    def test_area_outside_city_rejected(self):
        features = self.features + [
            area_feature(
                "amman",
                "عمّان",
                "outside",
                "Outside Area",
                (10, 10, 11, 11),
            ),
        ]

        self.save_features(features)

        with self.assertRaises(
            GeographicConfigurationError
        ):
            GeographicAssignmentService(self.path)

    def test_unknown_area_city_rejected(self):
        features = self.features + [
            area_feature(
                "zarqa",
                "الزرقاء",
                "zarqa-center",
                "وسط الزرقاء",
                (10, 10, 11, 11),
            ),
        ]

        self.save_features(features)

        with self.assertRaises(
            GeographicConfigurationError
        ):
            GeographicAssignmentService(self.path)

    def test_shared_area_boundary_returns_unknown_area(self):
        # Shared boundary between two area polygons.
        result = self.service.resolve(1, 2)

        self.assertEqual(result.city_id, "amman")
        self.assertIsNone(result.area_id)

    def test_city_boundary_is_not_guessed(self):
        with self.assertRaises(
            UnsupportedLocationError
        ):
            self.service.resolve(1, 4)

    def test_overlapping_cities_are_ambiguous(self):
        features = self.features + [
            city_feature(
                "test-city",
                "Test City",
                (1, 1, 3, 3),
            ),
        ]

        self.save_features(features)

        service = GeographicAssignmentService(self.path)

        with self.assertRaises(
            AmbiguousLocationError
        ):
            service.resolve(1.5, 1.5)

    def test_overlapping_areas_are_ambiguous(self):
        features = self.features + [
            area_feature(
                "amman",
                "عمّان",
                "overlap",
                "Overlapping Area",
                (1, 1, 3, 3),
            ),
        ]

        self.save_features(features)

        service = GeographicAssignmentService(self.path)

        with self.assertRaises(
            AmbiguousLocationError
        ):
            service.resolve(1.5, 1.5)

    def test_missing_file_rejected(self):
        with self.assertRaises(
            GeographicConfigurationError
        ):
            GeographicAssignmentService(
                Path(self.temp.name) / "missing.geojson"
            )


if __name__ == "__main__":
    unittest.main()

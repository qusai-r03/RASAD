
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


def square(x1, y1, x2, y2):
    """Create a synthetic GeoJSON polygon."""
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


def feature(municipality_id, area_id, geometry):
    return {
        "type": "Feature",
        "properties": {
            "municipalityId": municipality_id,
            "areaId": area_id,
            "areaName": area_id,
        },
        "geometry": geometry,
    }


class GeographicAssignmentTests(unittest.TestCase):

    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.path = Path(self.temp.name) / "areas.geojson"

        # These are fictional test polygons.
        # They are NOT actual boundaries in Jordan.
        self.features = [
            feature("amman", "amman-a", square(0, 0, 1, 1)),
            feature("amman", "amman-b", square(1, 0, 2, 1)),
            feature("irbid", "irbid-a", square(3, 0, 4, 1)),
        ]

        self.save_features(self.features)
        self.service = GeographicAssignmentService(self.path)

    def tearDown(self):
        self.temp.cleanup()

    def save_features(self, features):
        self.path.write_text(
            json.dumps({
                "type": "FeatureCollection",
                "features": features,
            }),
            encoding="utf-8",
        )

    def test_first_area(self):
        result = self.service.resolve(0.5, 0.5)

        self.assertEqual(result.municipality_id, "amman")
        self.assertEqual(result.area_id, "amman-a")

    def test_second_area_same_municipality(self):
        result = self.service.resolve(0.5, 1.5)

        self.assertEqual(result.municipality_id, "amman")
        self.assertEqual(result.area_id, "amman-b")

    def test_different_municipality(self):
        result = self.service.resolve(0.5, 3.5)

        self.assertEqual(result.municipality_id, "irbid")
        self.assertEqual(result.area_id, "irbid-a")

    def test_multiple_reports_same_area(self):
        first = self.service.resolve(0.2, 0.2)
        second = self.service.resolve(0.8, 0.8)

        self.assertEqual(first.area_id, second.area_id)
        self.assertEqual(
            first.municipality_id,
            second.municipality_id,
        )

    def test_firestore_field_names(self):
        result = self.service.resolve(0.5, 0.5)

        self.assertEqual(
            result.to_firestore_fields(),
            {
                "municipalityId": "amman",
                "areaId": "amman-a",
                "areaName": "amman-a",
            },
        )

    def test_unsupported_location(self):
        with self.assertRaises(UnsupportedLocationError):
            self.service.resolve(5.0, 5.0)

    def test_invalid_coordinates(self):
        coordinates = [
            (91, 0),
            (-91, 0),
            (0, 181),
            (0, -181),
            (float("nan"), 0),
            (float("inf"), 0),
            (None, 0),
            (True, 0),
        ]

        for latitude, longitude in coordinates:
            with self.subTest(
                latitude=latitude,
                longitude=longitude,
            ):
                with self.assertRaises(InvalidCoordinatesError):
                    self.service.resolve(latitude, longitude)

    def test_shared_boundary_is_not_guessed(self):
        with self.assertRaises(UnsupportedLocationError):
            self.service.resolve(0.5, 1.0)

    def test_overlapping_areas_are_ambiguous(self):
        overlapping_features = [
            feature("amman", "area-a", square(0, 0, 2, 2)),
            feature("irbid", "area-b", square(1, 1, 3, 3)),
        ]

        self.save_features(overlapping_features)

        service = GeographicAssignmentService(self.path)

        with self.assertRaises(AmbiguousLocationError):
            service.resolve(1.5, 1.5)

    def test_duplicate_area_ids_rejected(self):
        duplicate_features = [
            feature("amman", "same-area", square(0, 0, 1, 1)),
            feature("irbid", "same-area", square(3, 0, 4, 1)),
        ]

        self.save_features(duplicate_features)

        with self.assertRaises(GeographicConfigurationError):
            GeographicAssignmentService(self.path)

    def test_missing_boundary_file_rejected(self):
        missing_path = Path(self.temp.name) / "missing.geojson"

        with self.assertRaises(GeographicConfigurationError):
            GeographicAssignmentService(missing_path)


if __name__ == "__main__":
    unittest.main()

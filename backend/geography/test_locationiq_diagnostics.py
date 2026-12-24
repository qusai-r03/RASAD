"""Verify exact locality matching and safe rejection diagnostics."""
import unittest
from unittest.mock import patch

from backend.geography.service import (
    LocationIQGeographicAssignmentService, UnsupportedLocationError,
)


class LocationIQDiagnosticsTests(unittest.TestCase):
    def resolve(self, address):
        service = LocationIQGeographicAssignmentService(api_key="fake-key")
        with patch.object(service, "_lookup", return_value=address):
            return service.resolve(32.55, 35.85)

    def test_exact_arabic_city_alias(self):
        for name in ("إربد", "اربد", "إِرْبِد"):
            with self.subTest(name=name):
                assignment = self.resolve({"country_code": "jo", "city": name})
                self.assertEqual(assignment.city_id, "irbid")
                self.assertIsNone(assignment.area_id)

    def test_unknown_town_never_inferred_from_governorate(self):
        with self.assertRaises(UnsupportedLocationError) as exc:
            self.resolve({"country_code": "jo", "town": "Unknown Town",
                          "state": "Irbid", "road": "private road"})
        self.assertIn("unknown town", exc.exception.public_detail)
        self.assertNotIn("private road", exc.exception.public_detail)

    def test_missing_locality_rejected(self):
        with self.assertRaises(UnsupportedLocationError) as exc:
            self.resolve({"country_code": "jo", "state": "Irbid"})
        self.assertIn("تعذر تحديد اسم المدينة", exc.exception.public_detail)

    def test_foreign_location_rejected(self):
        with self.assertRaises(UnsupportedLocationError) as exc:
            self.resolve({"country_code": "xx", "city": "Irbid"})
        self.assertIn("الأردن", exc.exception.public_detail)

    def test_english_city_unchanged(self):
        self.assertEqual(self.resolve({"country_code": "jo", "city": "Irbid"}).city_id, "irbid")



    def test_aydoun_in_irbid_governorate(self):
        for field in ("city", "town"):
            for locality, state in (
                ("Aydoun", "Irbid Governorate"),
                ("Aidūn", "Irbid"),
                ("إيدون", "محافظة إربد"),
            ):
                with self.subTest(field=field, locality=locality, state=state):
                    result = self.resolve({"country_code": "jo", field: locality,
                                           "state": state})
                    self.assertEqual(result.city_id, "irbid")
                    self.assertIsNone(result.area_id)

    def test_aydoun_requires_irbid_governorate(self):
        for state in ("Mafraq Governorate", "", None):
            with self.subTest(state=state):
                with self.assertRaises(UnsupportedLocationError):
                    self.resolve({"country_code": "jo", "town": "Aydoun",
                                  "state": state})

    def test_aydoun_bani_hasan_is_not_irbid(self):
        result = self.resolve({"country_code": "jo", "town": "Aydoun Bani Hasan",
                               "state": "Mafraq Governorate"})
        self.assertEqual(result.city_id, "mafraq")

    def test_foreign_aydoun_never_assigned(self):
        with self.assertRaises(UnsupportedLocationError):
            self.resolve({"country_code": "xx", "town": "Aydoun",
                          "state": "Irbid Governorate"})

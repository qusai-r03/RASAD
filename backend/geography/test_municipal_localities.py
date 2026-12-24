"""Regression tests for all curated municipality/locality records."""
import unittest
from unittest.mock import patch

from backend.geography.municipal_localities import MUNICIPAL_LOCALITIES
from backend.geography.service import (
    AmbiguousLocationError, GeographicAssignment, LocationIQGeographicAssignmentService,
    UnsupportedLocationError,
)


class MunicipalLocalityTests(unittest.TestCase):
    def resolve(self, address, polygon=None):
        service = LocationIQGeographicAssignmentService(api_key="fixture")
        if polygon is not None:
            service._polygons = unittest.mock.Mock()
            service._polygons.resolve.return_value = polygon
        with patch.object(service, "_lookup", return_value=address):
            return service.resolve(32.55, 35.85)

    def test_every_record_and_alias_with_matching_governorate(self):
        self.assertEqual(set(MUNICIPAL_LOCALITIES), {
            "amman", "irbid", "zarqa", "salt", "madaba", "mafraq",
            "jerash", "ajloun", "karak", "tafilah", "maan", "aqaba",
        })
        for city_id, (arabic_state, state_aliases, rows) in MUNICIPAL_LOCALITIES.items():
            for row in rows:
                for alias in row:
                    for state in (f"{state_aliases[0]} Governorate", f"محافظة {arabic_state}"):
                        with self.subTest(city_id=city_id, alias=alias, state=state):
                            result = self.resolve({"country_code": "jo", "town": alias, "state": state})
                            self.assertEqual(result.city_id, city_id)
                            self.assertIsNone(result.area_id)

    def test_wrong_or_missing_governorate_rejects_each_locality(self):
        for city_id, (_, _, rows) in MUNICIPAL_LOCALITIES.items():
            for row in rows:
                for state in ("", None, "Unregistered governorate"):
                    with self.subTest(city_id=city_id, locality=row[0], state=state):
                        with self.assertRaises(UnsupportedLocationError):
                            self.resolve({"country_code": "jo", "town": row[0], "state": state})

    def test_explicit_independent_municipalities_remain_unsupported(self):
        for name, state in (
            ("Ramtha", "Irbid"), ("Kafr Yuba", "Irbid"), ("Umm Qais", "Irbid"),
            ("الرصيفة", "Zarqa"), ("سحاب", "Amman"), ("الجيزة", "Amman"),
            ("الفحيص", "Balqa"), ("ذيبان", "Madaba"), ("بلعما", "Mafraq"),
            ("ساكب", "Jerash"), ("كفرنجة", "Ajloun"), ("مؤاب", "Karak"),
            ("بصيرا", "Tafilah"), ("الشوبك", "Maan"), ("القويرة", "Aqaba"),
        ):
            with self.subTest(name=name, state=state):
                with self.assertRaises(UnsupportedLocationError):
                    self.resolve({"country_code": "jo", "town": name, "state": state})

    def test_all_existing_city_centres_remain_supported(self):
        for city in MUNICIPAL_LOCALITIES:
            with self.subTest(city=city):
                self.assertEqual(self.resolve({"country_code": "jo", "city": city}).city_id, city)

    def test_village_and_hamlet_supported_only_with_verified_locality(self):
        for field in ("village", "hamlet"):
            with self.subTest(field=field):
                self.assertEqual(self.resolve({"country_code": "jo", field: "Al Husn",
                                               "state": "Irbid"}).city_id, "irbid")
                with self.assertRaises(UnsupportedLocationError):
                    self.resolve({"country_code": "jo", field: "Al Husn"})
                with self.assertRaises(UnsupportedLocationError):
                    self.resolve({"country_code": "jo", field: "Unknown", "state": "Irbid"})

    def test_no_override_of_primary_or_inference_from_suburb(self):
        for extras in ({"city": "Ramtha", "village": "Al Husn"},
                       {"suburb": "Al Husn"}, {"county": "Irbid"},
                       {"road": "Al Husn"}):
            with self.subTest(extras=extras):
                with self.assertRaises(UnsupportedLocationError):
                    self.resolve({"country_code": "jo", "state": "Irbid", **extras})

    def test_governorate_distinguishes_homonyms(self):
        for name, state, expected in (
            ("النصر", "Amman", "amman"), ("النصر", "Irbid", "irbid"),
            ("Aydoun", "Irbid", "irbid"), ("Aydoun Bani Hasan", "Mafraq", "mafraq"),
        ):
            self.assertEqual(self.resolve({"country_code": "jo", "town": name,
                                           "state": state}).city_id, expected)
        for name, state in (("Aydoun", "Mafraq"), ("Aydoun Bani Hasan", "Irbid"),
                            ("Al Husn", "Amman"), ("Abu Nuseir", "Balqa")):
            with self.assertRaises(UnsupportedLocationError):
                self.resolve({"country_code": "jo", "town": name, "state": state})

    def test_foreign_location_and_polygon_disagreement(self):
        address = {"country_code": "jo", "town": "Al Husn", "state": "Irbid"}
        with self.assertRaises(UnsupportedLocationError):
            self.resolve({**address, "country_code": "xx"})
        with self.assertRaises(AmbiguousLocationError):
            self.resolve(address, GeographicAssignment("amman", "عمّان"))
        verified = GeographicAssignment("irbid", "إربد", "test_area", "Test Area")
        self.assertEqual(self.resolve(address, verified), verified)

    def test_recognized_city_and_conflicting_governorate_rejected(self):
        with self.assertRaises(AmbiguousLocationError):
            self.resolve({"country_code": "jo", "city": "Irbid", "state": "Mafraq"})

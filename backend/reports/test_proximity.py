import math
import unittest
from typing import get_args

from backend.ai.schemas import Category
from backend.reports.categories import VALID_CATEGORIES, READABLE_CATEGORIES
from backend.reports.proximity import (
    Point, SavedPlace, distance_m, format_distance, nearby_reports, match_approved_report,
)


def report(metres=0, **fields):
    return dict({
        "reportId": "r", "reviewStatus": "approved",
        "latitude": math.degrees(metres / 6371008.8), "longitude": 0,
    }, **fields)


def place(name="home", **changes):
    return SavedPlace(**dict({
        "owner_id": "u", "place_id": name, "point": Point(0, 0), "enabled": True,
    }, **changes))


class ProximityTests(unittest.TestCase):
    def test_radius(self):
        for metres in (0, 100, 499.99, 500, 500.01, 1000):
            with self.subTest(metres=metres):
                matches = nearby_reports("u", [report(metres)], [place()])
                self.assertEqual(len(matches), int(metres <= 500))
                if matches:
                    self.assertAlmostEqual(matches[0].distance_m, metres)

    def test_custom(self):
        self.assertFalse(nearby_reports("u", [report(301)], [place(radius_m=300)]))
        self.assertTrue(nearby_reports("u", [report(550)], [place(radius_m=600)]))

    def test_units(self):
        self.assertEqual(format_distance(450), "450 م")
        self.assertEqual(format_distance(1750), "1.75 كم")

    def test_identical_and_dateline(self):
        self.assertEqual(distance_m(Point(32, 35), Point(32, 35)), 0)
        self.assertAlmostEqual(distance_m(Point(0, 179.999), Point(0, -179.999)), 222.39, places=2)

    def test_invalid_points(self):
        for invalid in (None, True, 91, -91, "7", math.inf, math.nan, 10**500):
            with self.assertRaises(ValueError):
                Point(invalid, 0)
        for invalid in (-181, 181, None, math.nan):
            with self.assertRaises(ValueError):
                Point(0, invalid)
        for key in ("latitude", "longitude", "reportId"):
            row = report()
            del row[key]
            self.assertFalse(nearby_reports("u", [row], [place()]))

    def test_invalid_options(self):
        for value in (0, -1, None, math.nan, True):
            with self.assertRaises(ValueError):
                place(radius_m=value)
        with self.assertRaises(ValueError):
            Point(0, 0, -1)
        with self.assertRaises(ValueError):
            place(enabled="false")

    def test_visibility(self):
        for review in (None, "pending", "awaiting_review", "rejected", "unknown"):
            self.assertFalse(nearby_reports("u", [report(reviewStatus=review)], [place()]))
        self.assertFalse(nearby_reports("u", [report()], [
            place(enabled=False), place(owner_id="v"),
        ]))

    def test_three_places_duplicate_and_nearest(self):
        places = [place(), place("work", point=Point(.001, 0)), place("campus", point=Point(.002, 0))]
        matches = nearby_reports("u", [report(218), report(218)], places)
        self.assertEqual([m.place_id for m in matches], ["campus"])

    def test_stable_tie_and_multiple_reports(self):
        rows = [report(20), report(0, reportId="s")]
        result = nearby_reports("u", rows, [place("b"), place("a")])
        self.assertEqual([(m.report_id, m.place_id) for m in result], [("s", "a"), ("r", "a")])

    def test_corrected_pair(self):
        self.assertTrue(nearby_reports("u", [report(900, officialLatitude=0, officialLongitude=0)], [place()]))
        self.assertFalse(nearby_reports("u", [report(0, officialLatitude=1, officialLongitude=0)], [place()]))
        self.assertFalse(nearby_reports("u", [report(900, officialLatitude=0)], [place()]))

    def test_accuracy(self):
        saved = [place(point=Point(0, 0, 2))]
        for accuracy, expected in [(1, False), (80, True), (None, None)]:
            match = nearby_reports("u", [report(450, accuracy=accuracy)], saved)[0]
            self.assertIs(match.boundary_uncertain, expected)
        self.assertFalse(nearby_reports("u", [report(501, accuracy=150)], saved))

    def test_invalid_official_pair_never_falls_back_to_old_point(self):
        for correction in (
            {"officialLatitude": 0},
            {"officialLongitude": 0},
            {"officialLatitude": 91, "officialLongitude": 0},
            {"officialLatitude": 0, "officialLongitude": math.nan},
        ):
            with self.subTest(correction=correction):
                self.assertFalse(nearby_reports("u", [report(0, **correction)], [place()]))
                self.assertEqual(match_approved_report(
                    report(0, status="pending", **correction), [place()]), {})

    def test_invalid_accuracy_does_not_establish_certainty(self):
        saved = [place(point=Point(0, 0, 2))]
        for accuracy in (-1, True, math.nan, math.inf, "7"):
            with self.subTest(accuracy=accuracy):
                original = nearby_reports("u", [report(450, accuracy=accuracy)], saved)
                corrected = nearby_reports("u", [report(
                    900, officialLatitude=0, officialLongitude=0,
                    officialAccuracy=accuracy, accuracy=1)], saved)
                self.assertIsNone(original[0].boundary_uncertain)
                self.assertIsNone(corrected[0].boundary_uncertain)

    def test_approval_candidates_one_nearest_place_per_owner(self):
        places = [
            place("farther", point=Point(.003, 0)),
            place("b", point=Point(0, 0)),
            place("a", point=Point(0, 0)),
            place("disabled", enabled=False),
            place("school", owner_id="v"),
            place("far", owner_id="w", point=Point(1, 0)),
            place("off", owner_id="z", enabled=False),
        ]
        row = report(0, status="pending")
        result = match_approved_report(row, places)
        self.assertEqual(list(result), ["u", "v"])
        self.assertEqual(result["u"].place_id, "a")
        self.assertEqual(result["v"].place_id, "school")
        self.assertEqual(result["u"].report_id, "r")
        self.assertEqual(result, match_approved_report(row, reversed(places)))

    def test_approval_candidate_radius_and_status(self):
        for distance, expected in [(499.99, True), (500, True), (500.01, False)]:
            with self.subTest(distance=distance):
                self.assertEqual(bool(match_approved_report(
                    report(distance, status="In Progress"), [place()])), expected)
        for review in ("rejected", "awaiting_review", None):
            self.assertEqual(match_approved_report(
                report(status="pending", reviewStatus=review), [place()]), {})
        for status in ("resolved", "unknown", None):
            self.assertEqual(match_approved_report(report(status=status), [place()]), {})
        self.assertEqual(match_approved_report(report(status="pending", reportId=""), [place()]), {})
        with self.assertRaises(ValueError):
            match_approved_report(report(status="pending"), [dict()])

    def test_category_contract(self):
        self.assertEqual(VALID_CATEGORIES, set(get_args(Category)) - {"unknown"})
        self.assertEqual(READABLE_CATEGORIES - VALID_CATEGORIES, {"water_leak", "street_light"})

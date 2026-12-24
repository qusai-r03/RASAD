from datetime import datetime
import unittest
from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from backend.reports import shared_map as m
from backend.reports.proximity import Point, SavedPlace, match_approved_report

REPORT = dict(reviewStatus="approved", status="In Progress", latitude=32, longitude=35,
              officialCategory="pothole", areaName="old", citizenId="private",
              description="private", imageUrl="private", createdAt=datetime(2026, 1, 4))


class MapTests(unittest.TestCase):
    def test_allowlist_and_correction(self):
        pin = m.public_pin("r", dict(REPORT, officialLatitude=31, officialLongitude=36))
        self.assertEqual(pin, dict(reportId="r", latitude=31, longitude=36,
                         reviewStatus="approved", status="in_progress", officialCategory="pothole",
                         areaName=None, cityName=None, date="2026-01-04"))

    def test_reject_private_or_invalid(self):
        for change in [dict(reviewStatus=x) for x in (None, "rejected", "awaiting_review")] + [
                dict(status="unknown"), dict(latitude=True), dict(longitude=181),
                dict(latitude=float("nan")), dict(officialLatitude=32)]:
            self.assertIsNone(m.public_pin("r", dict(REPORT, **change)))

    def test_unknown_category(self):
        self.assertIsNone(m.public_pin("r", dict(REPORT, officialCategory="private"))["officialCategory"])

    def test_map_and_alert_candidates_through_employee_decisions(self):
        # Synthetic persisted snapshots; this does not invoke write endpoints.
        row = dict(REPORT, reviewStatus="awaiting_review", status="pending",
                   officialCategory=None, latitude=32, longitude=35,
                   citizenSelectedCategory="garbage", aiPredictedCategory="stray_dogs",
                   reportId="r")
        places = [SavedPlace(owner_id="u", place_id="home",
                             point=Point(32, 35), enabled=True)]
        self.assertIsNone(m.public_pin("r", row))
        self.assertEqual(match_approved_report(row, places), {})
        rejected = dict(row, reviewStatus="rejected")
        self.assertIsNone(m.public_pin("r", rejected))
        self.assertEqual(match_approved_report(rejected, places), {})

        approved = dict(row, reviewStatus="approved", officialCategory="pothole")
        self.assertEqual(m.public_pin("r", approved)["status"], "pending")
        self.assertEqual(match_approved_report(approved, places)["u"].place_id, "home")

        edited = dict(approved, officialCategory="damaged_sidewalk", status="in_progress")
        pin = m.public_pin("r", edited)
        self.assertEqual(pin["officialCategory"], "damaged_sidewalk")
        self.assertEqual(pin["status"], "in_progress")
        self.assertNotIn("citizenSelectedCategory", pin)
        self.assertNotIn("aiPredictedCategory", pin)
        self.assertIn("u", match_approved_report(edited, places))

        moved = dict(edited, officialLatitude=33, officialLongitude=35)
        self.assertEqual(m.public_pin("r", moved)["latitude"], 33)
        self.assertEqual(match_approved_report(moved, places), {})
        resolved = dict(edited, status="resolved")
        self.assertEqual(m.public_pin("r", resolved)["status"], "resolved")
        self.assertEqual(match_approved_report(resolved, places), {})

    def setUp(self):
        app = FastAPI()
        app.include_router(m.router)
        self.client = TestClient(app)
        self.db = MagicMock()
        self.collections = {k: MagicMock() for k in ("citizens", "employees", "reports")}
        self.db.collection.side_effect = self.collections.__getitem__
        self.citizen = self.collections["citizens"].document.return_value.get.return_value
        self.citizen.to_dict.return_value = dict(role="citizen", accountStatus="active")
        self.employee = self.collections["employees"].document.return_value.get.return_value
        self.query = self.collections["reports"].where.return_value.select.return_value.order_by.return_value
        self.query.start_after.return_value = self.query
        self.query.limit.return_value.stream.return_value = []
        for target, value in [(m.firestore, self.db), (m, "uid")]:
            patcher = patch.object(target, "client" if target is m.firestore else "verify_employee_token", return_value=value)
            patcher.start()
            self.addCleanup(patcher.stop)

    def request(self, path=""):
        return self.client.get("/reports/map"+path, headers={"Authorization": "Bearer test"})

    def test_no_token(self):
        self.assertIn(self.client.get("/reports/map").status_code, (401,403))

    def test_inactive(self):
        self.citizen.to_dict.return_value["accountStatus"] = "suspended"
        self.assertEqual(self.request().status_code,403)
        self.collections["reports"].where.assert_not_called()

    def test_employee(self):
        self.citizen.exists = False
        self.employee.to_dict.return_value = dict(role="employee", accountStatus="active", cityId="irbid")
        self.assertEqual(self.request().status_code,200)
        self.employee.to_dict.return_value["accountStatus"] = "suspended"
        self.assertEqual(self.request().status_code,403)

    def test_invalid_cursor(self):
        self.assertEqual(self.request("?after=a/b").status_code,400)

    @patch.object(m, "PAGE_SIZE", 1)
    def test_citizen_pages(self):
        row = MagicMock(id="one")
        row.to_dict.return_value = REPORT
        self.query.limit.return_value.stream.return_value = [row,row]
        response = self.request()
        self.assertIn("no-store",response.headers["cache-control"])
        self.assertEqual(response.json()["next"],"one")
        self.assertEqual(len(response.json()["items"]),1)
        self.assertNotIn("private",response.text)
        self.query.limit.return_value.stream.return_value = []
        self.assertEqual(self.request("?after=one").json(),dict(items=[],next=None))
        self.query.start_after.assert_called_once()

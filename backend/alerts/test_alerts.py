import unittest
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError

from backend.alerts.events import matches
from backend.alerts.routes import Place, router

PLACE = dict(name="Home", address="Amman", latitude=31.95, longitude=35.91,
             alertsEnabled=True)
REPORT = dict(reportId="r1", reviewStatus="approved", status="pending",
              latitude=31.95, longitude=35.91)


class AlertTests(unittest.TestCase):
    def eligible(self, report=REPORT, place=PLACE):
        return matches("user", {"places": {"home": place}}, report)

    def test_approval_required(self):
        for state in ("rejected", "awaiting_review", None):
            self.assertFalse(self.eligible(dict(REPORT, reviewStatus=state)))

    def test_active_only(self):
        self.assertTrue(self.eligible())
        self.assertTrue(self.eligible(dict(REPORT, status="in_progress")))
        self.assertFalse(self.eligible(dict(REPORT, status="resolved")))

    def test_disabled_and_distant(self):
        self.assertFalse(self.eligible(place=dict(PLACE, alertsEnabled=False)))
        self.assertFalse(self.eligible(place=dict(PLACE, latitude=32.1)))

    def test_official_coordinates_take_precedence(self):
        for pair in [(None, 35.91), (91, 35.91), (32.9, 35.91)]:
            self.assertFalse(self.eligible(dict(REPORT, officialLatitude=pair[0],
                                                officialLongitude=pair[1])))

    def test_input_validation(self):
        for field, value in (("latitude", True), ("latitude", 91), ("longitude", -181),
                             ("latitude", float("nan")), ("alertsEnabled", 1),
                             ("name", " "), ("address", "x"*121), ("name", "h"*61),
                             ("uid", "other"), ("radius", 1200)):
            with self.subTest(field=field), self.assertRaises(ValidationError):
                Place.model_validate({**PLACE, field: value})

    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.client = TestClient(app)

    def test_auth_required(self):
        for resource in ("saved-places", "notifications", "notification-settings"):
            self.assertEqual(self.client.get("/me/" + resource).status_code, 401)

    @patch("backend.alerts.routes.verify_session_token", return_value=("u", "1234567890"))
    @patch("backend.alerts.routes.load_account_profiles")
    def test_reject_employee_inactive_and_dual_role(self, profiles, token):
        citizen = dict(nationalId="1234567890", accountStatus="active", role="citizen")
        employee = dict(citizen, role="employee")
        for pair in [(None, employee), (citizen, employee),
                     (dict(citizen, accountStatus="disabled"), None)]:
            profiles.return_value = pair
            self.assertEqual(self.client.get("/me/saved-places").status_code, 403)

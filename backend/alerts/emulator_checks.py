"""Run explicitly against a loopback Firestore emulator only."""
import os
import unittest
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from uuid import uuid4

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from google.cloud.firestore import Client
from google.auth.credentials import AnonymousCredentials

from backend.alerts.events import QUEUE, dispatch, drain
from backend.alerts.routes import router
from backend.alerts.test_alerts import PLACE, REPORT
from backend.reports.employee_review import review_complaint
from backend.reports.employee_edits import edit_complaint
from backend.reports.correction_decisions import decide_correction


class FirestoreChecks(unittest.TestCase):
    def setUp(self):
        import re
        if not re.fullmatch(r"127\.0\.0\.1:[0-9]{1,5}", os.getenv("FIRESTORE_EMULATOR_HOST", "")):
            self.fail("Set FIRESTORE_EMULATOR_HOST to the loopback emulator")
        self.db = Client(project="demo-rasd-" + uuid4().hex[:12], credentials=AnonymousCredentials())
        self.addCleanup(self.db.close)
        self.uid, self.other, self.employee, self.rid = [uuid4().hex for _ in range(4)]
        for uid in (self.uid, self.other):
            self.db.document("citizens", uid).set(dict(uid=uid, accountStatus="active",
                                                        role="citizen", nationalId="1234567890"))
        self.db.document("employees", self.employee).set(dict(
            accountStatus="active", role="employee", cityId="amman"))
        self.report = self.db.document("reports", self.rid)
        self.report.set(dict(REPORT, reportId=self.rid, citizenId=self.uid, cityId="amman",
                             reviewStatus="awaiting_review", priority="medium"))
        self.enterContext(patch("firebase_admin.firestore.client", return_value=self.db))
        self.enterContext(patch("backend.alerts.routes.verify_session_token",
                                side_effect=lambda token: (token, "1234567890")))
        app = FastAPI()
        app.include_router(router)
        self.api = TestClient(app)

    def call(self, method, path, who=None, body=None):
        return self.api.request(method, "/me/" + path, json=body,
                                headers={"Authorization": who or self.other})

    def add(self, **extra):
        r = self.call("POST", "saved-places", body={**PLACE, **extra})
        self.assertEqual(r.status_code, 201, r.text)
        return r.json()["id"]

    def notes(self, who=None):
        return self.call("GET", "notifications", who).json()["items"]

    def approve(self):
        review_complaint(self.db, self.employee, self.rid, "approved", "pothole", "high")
        return next(job for job in self.db.collection(QUEUE).stream()
                    if job.get("reportId") == self.rid)

    def test_crud_and_ownership(self):
        key = self.add()
        url = "saved-places/" + key
        self.assertEqual(self.call("DELETE", url, self.uid).status_code, 404)
        self.assertEqual(self.call("PUT", url, self.uid, PLACE).status_code, 404)
        self.assertEqual(self.call("PUT", url, body=dict(PLACE, name="School")).status_code, 200)
        self.assertEqual(self.call("GET", "saved-places").json()["items"][0]["name"], "School")
        self.assertEqual(self.call("DELETE", url).status_code, 200)
        self.assertEqual(self.call("GET", "saved-places").json()["items"], [])

    def test_two_simultaneous_final_slots(self):
        self.add()
        self.add()
        with ThreadPoolExecutor(2) as pool:
            results = list(pool.map(lambda _: self.call("POST", "saved-places", body=PLACE).status_code,
                                    range(2)))
        self.assertEqual(sorted(results), [201, 409])
        self.assertEqual(len(self.call("GET", "saved-places").json()["items"]), 3)

    def test_duplicate_delivery_read_and_privacy(self):
        self.add()
        self.add(name="Office")
        job = self.approve()
        dispatch(self.db, job)
        note, = self.notes()
        self.assertEqual(note["type"], "nearbyReport")
        self.assertFalse({"latitude", "longitude", "citizenId", "placeId"} & note.keys())
        url = "notifications/" + note["id"] + "/read"
        self.assertEqual(self.call("PATCH", url, self.uid).status_code, 404)
        self.assertEqual(self.call("PATCH", url).status_code, 200)
        dispatch(self.db, job)
        self.assertTrue(self.notes()[0]["isRead"])
        self.assertEqual(len(self.notes()), 1)
        self.assertEqual(len(self.notes(self.uid)), 1)

    def test_settings(self):
        self.add()
        settings = {"reportUpdates": False, "nearbyAlerts": False}
        for who in (self.other, self.uid):
            self.assertEqual(self.call("PUT", "notification-settings", who, settings).json(), settings)
        dispatch(self.db, self.approve())
        self.assertEqual(self.notes(), [])
        self.assertEqual(self.notes(self.uid), [])

    def test_inactive_recipient(self):
        self.add()
        job = self.approve()
        self.db.document("citizens", self.other).update({"accountStatus": "disabled"})
        dispatch(self.db, job)
        self.assertFalse(list(self.db.collection("alertProfiles", self.other, "notifications").stream()))

    def test_lifecycle_and_paging(self):
        self.add()
        dispatch(self.db, self.approve())
        edit_complaint(self.db, self.employee, self.rid, "priority", "low")
        for status in ("in_progress", "resolved"):
            edit_complaint(self.db, self.employee, self.rid, "status", status)
        request = self.report.collection("correctionRequests").document()
        request.set(dict(citizenId=self.uid, reportId=self.rid, status="pending",
                         reasonType="incorrect_status"))
        decide_correction(self.db, self.employee, self.rid, request.id, "accepted",
                          reopen_resolved=True)
        drain(self.db)
        self.assertEqual([n["state"] for n in self.notes(self.uid)],
                         ["reopened", "resolved", "in_progress", "approved"])
        self.assertEqual(len(self.notes()), 1)
        page = self.call("GET", "notifications?limit=2", self.uid).json()
        second = self.call("GET", "notifications?limit=2&after="+page["next"], self.uid).json()
        self.assertEqual(page["items"] + second["items"], self.notes(self.uid))
        self.assertIsNone(second["next"])

    def test_late_place_not_eligible(self):
        job = self.approve()
        self.add()
        dispatch(self.db, job)
        self.assertEqual(self.notes(), [])

    def test_failed_approval_never_queues(self):
        self.report.update({"cityId": "irbid"})
        with self.assertRaises(HTTPException) as err:
            self.approve()
        self.assertEqual(err.exception.status_code, 403)
        self.assertFalse(list(self.db.collection(QUEUE).stream()))
        self.assertEqual(self.report.get().get("reviewStatus"), "awaiting_review")

    def test_rejection_only_goes_to_owner(self):
        self.add()
        review_complaint(self.db, self.employee, self.rid, "rejected", rejection_reason="Duplicate")
        drain(self.db)
        self.assertEqual(self.notes(), [])
        self.assertEqual(self.notes(self.uid)[0]["state"], "rejected")

    def test_partial_failure_retries(self):
        self.add()
        self.approve()
        from backend.alerts import events
        original = events.deliver

        def interrupted(db, job, uid, nearby):
            if nearby:
                raise RuntimeError("simulated interruption")
            original(db, job, uid, nearby)

        with patch.object(events, "deliver", side_effect=interrupted), self.assertLogs(events.log):
            drain(self.db)
        self.assertEqual(len(self.notes(self.uid)), 1)
        self.assertEqual(self.notes(), [])
        drain(self.db)
        self.assertEqual(len(self.notes(self.uid)), 1)
        self.assertEqual(len(self.notes()), 1)
        self.assertFalse(list(self.db.collection(QUEUE).stream()))

import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError

from backend.alerts import push
from backend.alerts.routes import PushDevice, citizen, router

FID = "c" + "A" * 21


class PushTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.app = app
        self.client = TestClient(app)

    def test_auth_required(self):
        for method in ("PUT", "DELETE"):
            self.assertEqual(self.client.request(method, "/me/push-device",
                                                json={"fid": FID}).status_code, 401)

    def test_strict_input(self):
        for data in ({"fid": ""}, {"fid": "/" * 22}, {"fid": 123},
                     {"fid": FID, "uid": "other"}):
            with self.subTest(data=data), self.assertRaises(ValidationError):
                PushDevice.model_validate(data)

    @patch("backend.alerts.routes.push.enabled", return_value=False)
    def test_disabled_registration(self, _enabled):
        self.app.dependency_overrides[citizen] = lambda: MagicMock(id="u")
        self.assertEqual(self.client.put("/me/push-device",
                                        json={"fid": FID}).status_code, 503)

    @patch("backend.alerts.routes.firestore.client")
    @patch("backend.alerts.routes.push.register_device")
    @patch("backend.alerts.routes.push.enabled", return_value=True)
    def test_register_uses_authenticated_owner(self, _enabled, register, db):
        self.app.dependency_overrides[citizen] = lambda: MagicMock(id="u")
        self.assertEqual(self.client.put("/me/push-device",
                                        json={"fid": FID}).json(), {"registered": True})
        register.assert_called_once_with(db.return_value, "u", FID)

    def test_payload_never_contains_report_or_account_data(self):
        message = push.message_for(FID)
        self.assertEqual(message.fid, FID)
        self.assertEqual(message.data, {"type": "inbox"})
        self.assertEqual(message.android.ttl, timedelta(minutes=10))

    def test_lease_and_account_ownership(self):
        now = datetime.now(timezone.utc)
        self.assertTrue(push.eligible_device({"uid": "u", "updatedAt": now}, "u", now))
        self.assertFalse(push.eligible_device({"uid": "v", "updatedAt": now}, "u", now))
        self.assertFalse(push.eligible_device(
            {"uid": "u", "updatedAt": now - timedelta(days=31)}, "u", now))
        self.assertFalse(push.eligible_device({"uid": "u", "updatedAt": None}, "u", now))

    @patch("backend.alerts.push.enabled", return_value=False)
    def test_disabled_never_reads_database(self, _enabled):
        db = MagicMock()
        push.notify(db, "u", False)
        db.collection.assert_not_called()

    @patch("backend.alerts.push.enabled", return_value=True)
    @patch("backend.alerts.push.messaging.send")
    def test_disabled_preference_never_sends(self, send, _enabled):
        db = MagicMock()
        db.collection.return_value.document.return_value.get.return_value.to_dict.return_value = {
            "settings": {"reportUpdates": False, "nearbyAlerts": False},
        }
        for nearby in (True, False):
            push.notify(db, "u", nearby)
        send.assert_not_called()

    @patch("backend.alerts.push.enabled", return_value=True)
    def test_database_failure_is_nonfatal(self, _enabled):
        db = MagicMock()
        db.collection.side_effect = RuntimeError("offline")
        with self.assertLogs("backend.alerts.push", level="WARNING"):
            push.notify(db, "u", True)

    @patch("backend.alerts.push.enabled", return_value=True)
    @patch("backend.alerts.push.messaging.send")
    def test_sends_only_current_active_owner(self, send, _enabled):
        db = MagicMock()
        profiles, citizens, employees, devices = (MagicMock() for _ in range(4))
        db.collection.side_effect = {
            "alertProfiles": profiles, "citizens": citizens,
            "employees": employees, push.DEVICES: devices,
        }.__getitem__
        profiles.document.return_value.get.return_value.to_dict.return_value = {}
        citizens.document.return_value.get.return_value.to_dict.return_value = {
            "role": "citizen", "accountStatus": "active",
        }
        employees.document.return_value.get.return_value.exists = False
        current, stale, other = (MagicMock() for _ in range(3))
        current.id = FID
        now = datetime.now(timezone.utc)
        for snapshot, uid, age in ((current, "u", 0), (stale, "u", 31), (other, "v", 0)):
            snapshot.reference.get.return_value.to_dict.return_value = {
                "uid": uid, "updatedAt": now - timedelta(days=age),
            }
        devices.where.return_value.stream.return_value = [current, stale, other]
        push.notify(db, "u", False)
        send.assert_called_once()
        self.assertEqual(send.call_args.args[0].fid, FID)
        self.assertEqual(send.call_args.args[0].data, {"type": "inbox"})

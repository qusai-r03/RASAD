import unittest

from datetime import datetime, timezone
from time import time
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.auth import registration_recovery as recovery
from backend.auth import routes
from backend.auth.registration_store import RegistrationConflict
from backend.auth.schemas import CompleteCitizenRegistrationRequest


def valid_request():
    return CompleteCitizenRegistrationRequest(
        firstName="Test",
        lastName="Citizen",
        nationalId="0123456789",
        dateOfBirth="2000-05-15",
        phoneNumber="+962790000000",
    )


def valid_profile():
    return {
        "uid": "test-user",
        "firstName": "Test",
        "lastName": "Citizen",
        "nationalId": "0123456789",
        "dateOfBirth": "2000-05-15",
        "phoneNumber": "+962790000000",
        "phoneVerified": True,
        "role": "citizen",
        "accountStatus": "active",
        "identityVerificationStatus": "verified",
        "createdAt": datetime.now(timezone.utc),
    }


class RegistrationRecoveryTests(unittest.TestCase):
    def setUp(self):
        self.profile = valid_profile()
        self.data = valid_request()

    def matches(self):
        return recovery.matches_completed_registration(
            self.profile,
            "test-user",
            self.data,
        )

    def test_identical_registration_recognized(self):
        self.assertTrue(self.matches())

    def test_wrong_uid_rejected(self):
        self.profile["uid"] = "different-user"
        self.assertFalse(self.matches())

    def test_wrong_national_id_rejected(self):
        self.profile["nationalId"] = "9999999999"
        self.assertFalse(self.matches())

    def test_wrong_phone_rejected(self):
        self.profile["phoneNumber"] = "+962780000000"
        self.assertFalse(self.matches())

    def test_wrong_first_name_rejected(self):
        self.profile["firstName"] = "Different"
        self.assertFalse(self.matches())

    def test_wrong_last_name_rejected(self):
        self.profile["lastName"] = "Different"
        self.assertFalse(self.matches())

    def test_wrong_birth_date_rejected(self):
        self.profile["dateOfBirth"] = "1999-01-01"
        self.assertFalse(self.matches())

    def test_employee_rejected(self):
        self.profile["role"] = "employee"
        self.assertFalse(self.matches())

    def test_admin_rejected(self):
        self.profile["role"] = "admin"
        self.assertFalse(self.matches())

    def test_unverified_phone_rejected(self):
        self.profile["phoneVerified"] = False
        self.assertFalse(self.matches())

    def test_numeric_phone_flag_rejected(self):
        self.profile["phoneVerified"] = 1
        self.assertFalse(self.matches())

    def test_unverified_identity_rejected(self):
        self.profile["identityVerificationStatus"] = "pending"
        self.assertFalse(self.matches())

    def test_missing_creation_timestamp_rejected(self):
        del self.profile["createdAt"]
        self.assertFalse(self.matches())

    def test_missing_role_rejected(self):
        del self.profile["role"]
        self.assertFalse(self.matches())

    def test_missing_national_id_rejected(self):
        del self.profile["nationalId"]
        self.assertFalse(self.matches())

    def test_missing_phone_rejected(self):
        del self.profile["phoneNumber"]
        self.assertFalse(self.matches())

    def test_non_active_profile_rejected(self):
        self.profile["accountStatus"] = "inactive"
        self.assertFalse(self.matches())

    def test_name_whitespace_normalized(self):
        self.profile["firstName"] = "  Test  "
        self.assertTrue(self.matches())

    def test_missing_profile_rejected(self):
        self.profile = None
        self.assertFalse(self.matches())

    def test_profile_remains_unchanged(self):
        original = self.profile.copy()
        self.assertTrue(self.matches())
        self.assertEqual(self.profile, original)


class RecoveryTransactionTests(unittest.TestCase):
    def setUp(self):
        self.db = MagicMock()
        self.tx = MagicMock()
        self.data = valid_request()

        self.citizen = MagicMock()
        self.employee = MagicMock()

        self.db.collection.side_effect = {
            "citizens": self.citizen,
            "employees": self.employee,
        }.__getitem__

        self.citizen_snapshot = (
            self.citizen.document.return_value.get.return_value
        )

        self.employee_snapshot = (
            self.employee.document.return_value.get.return_value
        )

        self.citizen_snapshot.exists = True
        self.citizen_snapshot.to_dict.return_value = valid_profile()
        self.employee_snapshot.exists = False

    def inspect(self):
        return recovery._check_completed_registration(
            self.tx,
            self.db,
            "test-user",
            self.data,
        )

    def test_valid_transaction(self):
        self.assertTrue(self.inspect())

    def test_missing_citizen(self):
        self.citizen_snapshot.exists = False
        self.assertFalse(self.inspect())

    def test_conflicting_roles(self):
        self.employee_snapshot.exists = True
        self.assertFalse(self.inspect())

    def test_no_writes(self):
        self.inspect()

        self.tx.create.assert_not_called()
        self.tx.set.assert_not_called()
        self.tx.update.assert_not_called()
        self.tx.delete.assert_not_called()

    def test_same_transaction_used(self):
        self.inspect()

        self.citizen.document.return_value.get.assert_called_once_with(
            transaction=self.tx
        )

        self.employee.document.return_value.get.assert_called_once_with(
            transaction=self.tx
        )

    def test_invalid_uid(self):
        self.assertFalse(
            recovery.registration_already_completed(
                self.db,
                "invalid/uid",
                self.data,
            )
        )

        self.db.transaction.assert_not_called()


class RecoveryEndpointTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(routes.router)

        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.data = valid_request().model_dump()

        self.token = {
            "uid": "test-user",
            "auth_time": int(time()),
            "firebase": {"sign_in_provider": "phone"},
        }

        self.user = SimpleNamespace(
            phone_number=self.data["phoneNumber"],
            email=self.data["nationalId"] + "@rasd.invalid",
        )

        def mock(target, name, value):
            item = patch.object(target, name, return_value=value)
            result = item.start()
            self.addCleanup(item.stop)
            return result

        self.verify = mock(
            routes.auth,
            "verify_id_token",
            self.token,
        )

        self.get_user = mock(routes.auth, "get_user", self.user)

        self.government = mock(
            routes,
            "verify_government_citizen",
            True,
        )

        self.database = mock(routes.firestore, "client", MagicMock())

        self.register = mock(routes, "register_citizen", None)
        self.register.side_effect = RegistrationConflict()

        self.recovered = mock(
            routes,
            "registration_already_completed",
            True,
        )

    def post(self):
        return self.client.post(
            "/auth/complete-citizen",
            json=self.data,
            headers={"Authorization": "Bearer test-token"},
        )

    def test_completed_registration_returns_success(self):
        response = self.post()

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["success"])
        self.assertEqual(response.json()["uid"], "test-user")
        self.assertEqual(response.json()["role"], "citizen")

    def test_conflicting_account_remains_rejected(self):
        self.recovered.return_value = False
        self.assertEqual(self.post().status_code, 409)

    def test_invalid_token_cannot_recover(self):
        self.verify.side_effect = ValueError("invalid")
        self.assertEqual(self.post().status_code, 401)
        self.recovered.assert_not_called()

    def test_wrong_phone_cannot_recover(self):
        self.user.phone_number = "+962780000000"
        self.assertEqual(self.post().status_code, 403)
        self.recovered.assert_not_called()

    def test_wrong_login_identifier_cannot_recover(self):
        self.user.email = "wrong@rasd.invalid"
        self.assertEqual(self.post().status_code, 403)
        self.recovered.assert_not_called()

    def test_expired_phone_authentication_cannot_recover(self):
        self.token["auth_time"] = int(time()) - 700
        self.assertEqual(self.post().status_code, 403)
        self.recovered.assert_not_called()

    def test_failed_government_verification_cannot_recover(self):
        self.government.return_value = False
        self.assertEqual(self.post().status_code, 400)
        self.recovered.assert_not_called()

    def test_recovery_database_failure(self):
        self.recovered.side_effect = RuntimeError("private-data")

        response = self.post()

        self.assertEqual(response.status_code, 503)
        self.assertNotIn("private-data", response.text)

    def test_new_registration_skips_recovery(self):
        self.register.side_effect = None

        response = self.post()

        self.assertEqual(response.status_code, 200)
        self.recovered.assert_not_called()

    def test_recovery_response_excludes_private_data(self):
        response = self.post()

        self.assertEqual(response.status_code, 200)
        self.assertNotIn(self.data["nationalId"], response.text)
        self.assertNotIn(self.data["phoneNumber"], response.text)


if __name__ == "__main__":
    unittest.main()

import unittest
from unittest.mock import MagicMock, patch
from types import SimpleNamespace
from time import time

from fastapi import FastAPI
from fastapi.testclient import TestClient
from firebase_admin import firestore

from backend.auth import registration_store as store
from backend.auth import routes
from backend.auth.schemas import CompleteCitizenRegistrationRequest


def valid_data():
    return CompleteCitizenRegistrationRequest(
        firstName="Test",
        lastName="Citizen",
        nationalId="0123456789",
        dateOfBirth="2000-05-15",
        phoneNumber="+962790000000",
    )


class RegistrationStoreTests(unittest.TestCase):
    def setUp(self):
        self.db = MagicMock()
        self.tx = MagicMock()
        self.data = valid_data()
        self.uid = "test-citizen"

        self.collections = {
            "citizens": MagicMock(),
            "employees": MagicMock(),
            "_registrationLocks": MagicMock(),
        }

        self.db.collection.side_effect = self.collections.__getitem__

        for collection in self.collections.values():
            collection.document.return_value.get.return_value.exists = False

        self.citizen = self.collections["citizens"].document.return_value
        self.employee = self.collections["employees"].document.return_value
        self.lock = self.collections["_registrationLocks"].document.return_value

        match = patch.object(store, "_has_match", return_value=False)
        self.match = match.start()
        self.addCleanup(match.stop)

    def write(self):
        store._write_citizen(
            self.tx, self.db, self.uid, self.data
        )

    def assert_rejected(self):
        with self.assertRaises(store.RegistrationConflict):
            self.write()

        self.tx.set.assert_not_called()
        self.tx.create.assert_not_called()

    def test_successful_registration(self):
        self.write()
        self.tx.create.assert_called_once()
        self.tx.set.assert_called_once()

    def test_existing_citizen_uid(self):
        self.citizen.get.return_value.exists = True
        self.assert_rejected()

    def test_existing_employee_uid(self):
        self.employee.get.return_value.exists = True
        self.assert_rejected()

    def test_duplicate_citizen_national_id(self):
        self.match.side_effect = [True]
        self.assert_rejected()

    def test_duplicate_citizen_phone(self):
        self.match.side_effect = [False, True]
        self.assert_rejected()

    def test_duplicate_employee_national_id(self):
        self.match.side_effect = [False, False, True]
        self.assert_rejected()

    def test_duplicate_employee_phone(self):
        self.match.side_effect = [False, False, False, True]
        self.assert_rejected()

    def test_all_four_uniqueness_checks(self):
        self.write()
        self.assertEqual(self.match.call_count, 4)

    def test_all_queries_share_transaction(self):
        self.write()

        for call in self.match.call_args_list:
            self.assertIs(call.args[3], self.tx)

    def test_document_reads_share_transaction(self):
        self.write()

        for ref in (self.citizen, self.employee, self.lock):
            ref.get.assert_called_once_with(transaction=self.tx)

    def test_role_forced_to_citizen(self):
        self.write()
        document = self.tx.create.call_args.args[1]
        self.assertEqual(document["role"], "citizen")

    def test_authenticated_uid_used(self):
        self.write()
        document = self.tx.create.call_args.args[1]
        self.assertEqual(document["uid"], self.uid)

    def test_phone_verified(self):
        self.write()
        document = self.tx.create.call_args.args[1]
        self.assertIs(document["phoneVerified"], True)

    def test_identity_verified(self):
        self.write()
        document = self.tx.create.call_args.args[1]
        self.assertEqual(
            document["identityVerificationStatus"],
            "verified",
        )

    def test_password_never_stored(self):
        self.write()
        document = self.tx.create.call_args.args[1]
        self.assertNotIn("password", document)
        self.assertNotIn("confirmPassword", document)

    def test_server_timestamp(self):
        self.write()
        document = self.tx.create.call_args.args[1]
        self.assertIs(
            document["createdAt"],
            firestore.SERVER_TIMESTAMP,
        )

    def test_lock_has_no_personal_data(self):
        self.write()
        lock_data = self.tx.set.call_args.args[1]
        self.assertEqual(
            set(lock_data),
            {"revision", "updatedAt"},
        )

    def test_initial_lock_revision(self):
        self.write()
        self.assertEqual(
            self.tx.set.call_args.args[1]["revision"],
            1,
        )

    def test_existing_lock_revision(self):
        snapshot = self.lock.get.return_value
        snapshot.exists = True
        snapshot.to_dict.return_value = {"revision": 7}
        self.write()
        self.assertEqual(
            self.tx.set.call_args.args[1]["revision"],
            8,
        )

    def test_corrupt_lock_rejected(self):
        snapshot = self.lock.get.return_value
        snapshot.exists = True
        snapshot.to_dict.return_value = {"revision": "bad"}

        with self.assertRaises(RuntimeError):
            self.write()

        self.tx.create.assert_not_called()

    def test_database_failure_prevents_writes(self):
        self.match.side_effect = RuntimeError("unavailable")

        with self.assertRaises(RuntimeError):
            self.write()

        self.tx.create.assert_not_called()
        self.tx.set.assert_not_called()

    def test_empty_uid_rejected(self):
        with self.assertRaises(ValueError):
            store.register_citizen(self.db, "", self.data)

    def test_invalid_uid_rejected(self):
        with self.assertRaises(ValueError):
            store.register_citizen(self.db, "bad/uid", self.data)

    def test_legacy_jordanian_phone(self):
        variants = store.phone_variants("+962790000000")
        self.assertIn("0790000000", variants)
        self.assertIn("962790000000", variants)
        self.assertIn("00962790000000", variants)

    def test_international_phone_preserved(self):
        variants = store.phone_variants("+491234567890")
        self.assertIn("+491234567890", variants)

    def test_creation_precondition_used(self):
        self.write()
        self.assertIs(
            self.tx.create.call_args.args[0],
            self.citizen,
        )
        self.tx.update.assert_not_called()


class CompleteRegistrationEndpointTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(routes.router)
        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.data = valid_data().model_dump()

        self.token = {
            "uid": "test-citizen",
            "auth_time": int(time()),
            "firebase": {"sign_in_provider": "phone"},
        }

        self.user = SimpleNamespace(
            phone_number=self.data["phoneNumber"],
            email=self.data["nationalId"] + "@rasd.invalid",
        )

        def mock(target, name, value):
            item = patch.object(target, name, return_value=value)
            function = item.start()
            self.addCleanup(item.stop)
            return function

        self.verify = mock(routes.auth, "verify_id_token", self.token)
        self.get_user = mock(routes.auth, "get_user", self.user)
        self.government = mock(
            routes, "verify_government_citizen", True
        )
        self.database = mock(routes.firestore, "client", MagicMock())
        self.register = mock(routes, "register_citizen", None)

    def post(self):
        return self.client.post(
            "/auth/complete-citizen",
            json=self.data,
            headers={"Authorization": "Bearer test-token"},
        )

    def test_success(self):
        response = self.post()
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["role"], "citizen")
        self.register.assert_called_once()

    def test_revoked_token_check(self):
        self.post()
        self.verify.assert_called_once_with(
            "test-token", check_revoked=True
        )

    def test_invalid_token(self):
        self.verify.side_effect = ValueError("invalid")
        self.assertEqual(self.post().status_code, 401)
        self.register.assert_not_called()

    def test_wrong_provider(self):
        self.token["firebase"]["sign_in_provider"] = "password"
        self.assertEqual(self.post().status_code, 403)
        self.register.assert_not_called()

    def test_expired_phone_verification(self):
        self.token["auth_time"] = int(time()) - 700
        self.assertEqual(self.post().status_code, 403)
        self.register.assert_not_called()

    def test_phone_mismatch(self):
        self.user.phone_number = "+962780000000"
        self.assertEqual(self.post().status_code, 403)
        self.register.assert_not_called()

    def test_login_identifier_mismatch(self):
        self.user.email = "different@rasd.invalid"
        self.assertEqual(self.post().status_code, 403)
        self.register.assert_not_called()

    def test_wrong_government_identity(self):
        self.government.return_value = False
        self.assertEqual(self.post().status_code, 400)
        self.register.assert_not_called()

    def test_registration_conflict(self):
        self.register.side_effect = store.RegistrationConflict()
        self.assertEqual(self.post().status_code, 409)

    def test_database_unavailable(self):
        self.register.side_effect = RuntimeError("private-error")
        response = self.post()
        self.assertEqual(response.status_code, 503)
        self.assertNotIn("private-error", response.text)

    def test_response_excludes_personal_information(self):
        response = self.post()
        self.assertEqual(response.status_code, 200)
        self.assertNotIn(self.data["nationalId"], response.text)
        self.assertNotIn(self.data["phoneNumber"], response.text)


if __name__ == "__main__":
    unittest.main()

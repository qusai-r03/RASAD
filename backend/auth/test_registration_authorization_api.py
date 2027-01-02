import unittest

from time import time
from types import SimpleNamespace
from unittest.mock import MagicMock, patch

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.auth import routes
from backend.auth import registration_store as store
from backend.auth.registration_authorization import (
    InvalidRegistrationAuthorization,
)
from backend.auth.schemas import CompleteCitizenRegistrationRequest


class AuthorizationEndpointTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(routes.router)

        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.data = {
            "firstName": "Test",
            "lastName": "Citizen",
            "nationalId": "0123456789",
            "dateOfBirth": "2000-05-15",
            "phoneNumber": "+962790000000",
        }

        self.token = {
            "uid": "test-user",
            "auth_time": int(time()),
            "phone_number": self.data["phoneNumber"],
            "firebase": {
                "sign_in_provider": "phone",
            },
        }

        self.user = SimpleNamespace(
            phone_number=self.data["phoneNumber"],
            email=None,
        )

        self.db = MagicMock()

        self.db.collection.return_value.document.return_value.get.return_value.exists = False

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

        self.get_user = mock(
            routes.auth,
            "get_user",
            self.user,
        )

        self.government = mock(
            routes,
            "verify_government_citizen",
            True,
        )

        self.database = mock(
            routes.firestore,
            "client",
            self.db,
        )

        self.duplicate = mock(
            routes,
            "national_id_already_registered",
            False,
        )

        self.reference = MagicMock()

        self.reference_factory = mock(
            routes,
            "authorization_reference",
            self.reference,
        )

        self.register = mock(
            routes,
            "register_citizen",
            None,
        )

    def authorize(self, header="Bearer test-token", **changes):
        return self.client.post(
            "/auth/authorize-citizen",
            json={**self.data, **changes},
            headers={"Authorization": header},
        )

    def complete(self, ticket=None):
        headers = {"Authorization": "Bearer test-token"}

        if ticket is not None:
            headers["X-Registration-Authorization"] = ticket

        return self.client.post(
            "/auth/complete-citizen",
            json=self.data,
            headers=headers,
        )

    def linked_user(self):
        self.user.email = "0123456789@rasd.invalid"
        self.token["firebase"]["sign_in_provider"] = "password"

    def prepare_link(self):
        self.user.disabled = False
        self.user.custom_claims = {}
        self.user.provider_data = [SimpleNamespace(provider_id="phone")]
        self.user.user_metadata = SimpleNamespace(creation_timestamp=int(time()*1000))
        self.reference.id = "pending-example"
        self.db.collection.return_value.where.return_value.limit.return_value.stream.side_effect = lambda: iter(())
        self.lock = self.db.collection.return_value.document.return_value
        self.update = self.enterContext(patch.object(routes.auth, "update_user"))
        self.update.return_value = SimpleNamespace(
            uid="test-user", phone_number=self.data["phoneNumber"],
            email="0123456789@rasd.invalid",
        )

    def link(self, **changes):
        return self.client.post(
            "/auth/link-citizen",
            json={**self.data, "password": "Demo-only123", **changes},
            headers={"Authorization": "Bearer test-token"},
        )

    def test_link_new_phone_and_complete(self):
        self.prepare_link()
        result = self.link()
        self.assertEqual(result.status_code, 200)
        self.update.assert_called_once_with(
            "test-user", email="0123456789@rasd.invalid",
            password="Demo-only123", email_verified=False,
        )
        self.assertNotIn("Demo-only123", result.text + str(self.reference.set.call_args))
        self.linked_user()
        self.assertEqual(self.complete(result.json()["registrationAuthorization"]).status_code, 200)

    def test_link_recovery_needs_previous_pending_record_and_new_otp(self):
        self.prepare_link()
        self.user.user_metadata.creation_timestamp -= 3600000
        previous = self.reference.get.return_value
        previous.to_dict.return_value = None
        self.assertEqual(self.link().status_code, 409)
        from datetime import datetime, timezone
        previous.to_dict.return_value = {
            "purpose": "citizen-registration", "consumed": True,
            "issuedAt": datetime.fromtimestamp(time()-3590, timezone.utc),
        }
        self.assertEqual(self.link().status_code, 409)
        previous.to_dict.return_value["consumed"] = False
        self.token["auth_time"] -= 600
        self.assertEqual(self.link().status_code, 403)
        self.update.assert_not_called()
        self.token["auth_time"] = int(time())
        self.assertEqual(self.link().status_code, 200)

    def test_link_rejects_bad_data_and_unauthorized_updates(self):
        self.prepare_link()
        for changes in ({"uid": "other"}, {"password": "abc"}, {"email": "fake"}):
            response = self.link(**changes)
            self.assertEqual(response.status_code, 422)
            self.assertNotIn("Demo-only123", response.text)
        self.assertEqual(self.link(phoneNumber="+962790000001").status_code, 403)
        self.government.return_value = False
        self.assertEqual(self.link().status_code, 400)
        self.government.return_value = True
        self.duplicate.return_value = True
        self.assertEqual(self.link().status_code, 409)
        self.duplicate.return_value = False
        self.user.email = "0123456789@rasd.invalid"
        self.assertEqual(self.link().status_code, 409)
        self.user.email = None
        self.user.provider_data.append(SimpleNamespace(provider_id="password"))
        self.assertEqual(self.link().status_code, 409)
        self.update.assert_not_called()

    def test_link_exclusive_claim(self):
        self.prepare_link()
        self.lock.create.side_effect = routes.AlreadyExists("concurrent request")
        self.assertEqual(self.link().status_code, 409)
        self.update.assert_not_called()

    def test_link_ambiguous_write_keeps_lock(self):
        self.prepare_link()
        self.update.side_effect = TimeoutError("Demo-only123")
        response = self.link()
        self.assertEqual(response.status_code, 503)
        self.assertNotIn("Demo-only123", response.text)
        self.lock.delete.assert_not_called()

    def test_link_diagnostic_identifies_failure_without_secrets(self):
        self.prepare_link()
        self.update.side_effect = TimeoutError("private-provider-message")
        with self.assertLogs("uvicorn.error", level="INFO") as logs:
            self.assertEqual(self.link().status_code, 503)
            self.assertEqual(self.link(uid="user-input").status_code, 422)
        output = " ".join(logs.output)
        self.assertIn("RASD_REG route=/auth/link-citizen status=503", output)
        self.assertIn("at=_link_unregistered:", output)
        self.assertIn("cause=TimeoutError", output)
        self.assertIn("status=422", output)
        for secret in [*self.data.values(), "Demo-only123", "private-provider-message",
                       "test-token", "test-user", "user-input"]:
            self.assertNotIn(secret, output)

    def test_signup_logs_distinguish_routes(self):
        self.prepare_link()
        with self.assertLogs("uvicorn.error", level="INFO") as logs:
            self.assertEqual(self.authorize().status_code, 200)
            self.lock.create.side_effect = routes.AlreadyExists("in progress")
            self.assertEqual(self.link().status_code, 409)
        output = " ".join(logs.output)
        self.assertIn("/authorize-citizen status=200", output)
        self.assertIn("/link-citizen status=409", output)
        self.assertIn("cause=AlreadyExists", output)

    def old_lock(self, seconds=1200):
        from datetime import datetime, timezone
        self.prepare_link()
        self.user.user_metadata.creation_timestamp -= seconds * 1000
        self.reference.get.return_value.to_dict.return_value = None
        snapshot = MagicMock(exists=True)
        snapshot.to_dict.return_value = {
            "startedAt": datetime.fromtimestamp(time()-seconds+4, timezone.utc)
        }
        # Citizen, employee, then lock read.
        self.lock.get.side_effect = [MagicMock(exists=False), MagicMock(exists=False), snapshot]
        return snapshot

    def test_old_lock_recovers_only_with_version_precondition(self):
        snapshot = self.old_lock()
        self.assertEqual(self.link().status_code, 200)
        self.db.write_option.assert_called_once_with(last_update_time=snapshot.update_time)
        self.lock.update.assert_called_once_with(
            {"state": "writing"}, option=self.db.write_option.return_value
        )
        self.update.assert_called_once()

    def test_old_lock_refuses_concurrent_change(self):
        self.old_lock()
        self.lock.update.side_effect = routes.FailedPrecondition("another worker")
        self.assertEqual(self.link().status_code, 409)
        self.update.assert_not_called()

    def test_old_lock_requires_cooldown(self):
        self.old_lock(seconds=450)
        self.assertEqual(self.link().status_code, 409)
        self.update.assert_not_called()

    def test_unknown_write_outcome_is_never_reclaimed(self):
        snapshot = self.old_lock()
        snapshot.to_dict.return_value["state"] = "writing"
        self.assertEqual(self.link().status_code, 409)
        self.update.assert_not_called()

    def test_rejected_signup_rechecks_firebase_before_update(self):
        snapshot = self.old_lock()
        snapshot.to_dict.return_value["state"] = "rejected"
        self.get_user.side_effect = [self.user, SimpleNamespace(
            **{**vars(self.user), "email": "existing@example.org"}
        )]
        self.assertEqual(self.link().status_code, 409)
        self.update.assert_not_called()

    def test_provider_rejection_sanitized_and_recoverable(self):
        from firebase_admin.exceptions import PermissionDeniedError
        self.prepare_link()
        response = MagicMock(status_code=403)
        response.json.return_value = {"error": {
            "message": "sensitive details", "status": "PERMISSION_DENIED",
            "details": [{"reason": "IAM_PERMISSION_DENIED"}],
        }}
        self.update.side_effect = PermissionDeniedError("private", http_response=response)
        with self.assertLogs("uvicorn.error", level="INFO") as logs:
            self.assertEqual(self.link().status_code, 503)
        output = " ".join(logs.output)
        self.assertIn("firebase_http=403 reason=IAM_PERMISSION_DENIED", output)
        self.assertNotIn("sensitive details", output)
        self.assertNotIn("private", output)
        self.lock.update.assert_called_once_with({"state": "rejected"})

    def test_authorization_success(self):
        response = self.authorize()
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["authorized"])

    def test_expiration_is_five_minutes(self):
        self.assertEqual(
            self.authorize().json()["expiresIn"],
            300,
        )

    def test_random_authorization_returned(self):
        first = self.authorize().json()["registrationAuthorization"]
        second = self.authorize().json()["registrationAuthorization"]

        self.assertEqual(len(first), 43)
        self.assertNotEqual(first, second)

    def test_authorization_not_cached(self):
        response = self.authorize()
        self.assertEqual(response.headers["cache-control"], "no-store")

    def test_token_revocation_checked(self):
        self.authorize()

        self.verify.assert_called_once_with(
            "test-token",
            check_revoked=True,
        )

    def test_invalid_bearer_rejected(self):
        self.assertEqual(
            self.authorize("Basic test").status_code,
            401,
        )

    def test_invalid_token_rejected(self):
        self.verify.side_effect = ValueError("invalid")

        self.assertEqual(self.authorize().status_code, 401)
        self.reference.set.assert_not_called()

    def test_password_cannot_issue_authorization(self):
        self.linked_user()

        self.assertEqual(self.authorize().status_code, 403)
        self.reference.set.assert_not_called()

    def test_expired_phone_authentication_rejected(self):
        self.token["auth_time"] = int(time()) - 400

        self.assertEqual(self.authorize().status_code, 403)

    def test_future_phone_authentication_rejected(self):
        self.token["auth_time"] = int(time()) + 400

        self.assertEqual(self.authorize().status_code, 403)

    def test_missing_auth_time_rejected(self):
        del self.token["auth_time"]

        self.assertEqual(self.authorize().status_code, 403)

    def test_wrong_phone_rejected(self):
        self.user.phone_number = "+962780000000"

        self.assertEqual(self.authorize().status_code, 403)

    def test_token_phone_mismatch_rejected(self):
        self.token["phone_number"] = "+962780000000"

        self.assertEqual(self.authorize().status_code, 403)

    def test_wrong_existing_email_rejected(self):
        self.user.email = "9999999999@rasd.invalid"

        self.assertEqual(self.authorize().status_code, 403)

    def test_government_rejection(self):
        self.government.return_value = False

        self.assertEqual(self.authorize().status_code, 400)
        self.reference.set.assert_not_called()

    def test_duplicate_identity_rejected(self):
        self.duplicate.return_value = True

        self.assertEqual(self.authorize().status_code, 409)
        self.reference.set.assert_not_called()

    def test_existing_profile_rejected(self):
        self.db.collection.return_value.document.return_value.get.return_value.exists = True

        self.assertEqual(self.authorize().status_code, 409)

    def test_role_injection_rejected(self):
        self.assertEqual(
            self.authorize(role="employee").status_code,
            422,
        )

    def test_authorization_saved_once(self):
        self.authorize()

        self.reference.set.assert_called_once()

    def test_plaintext_authorization_not_stored(self):
        response = self.authorize()

        token = response.json()["registrationAuthorization"]
        record = self.reference.set.call_args.args[0]

        self.assertNotIn(token, str(record))

    def test_personal_information_not_returned(self):
        response = self.authorize()

        self.assertNotIn(self.data["nationalId"], response.text)
        self.assertNotIn(self.data["phoneNumber"], response.text)

    def test_database_failure_handled(self):
        self.reference.set.side_effect = RuntimeError("private")

        response = self.authorize()

        self.assertEqual(response.status_code, 503)
        self.assertNotIn("private", response.text)

    def test_password_without_authorization_rejected(self):
        self.linked_user()

        self.assertEqual(self.complete().status_code, 403)
        self.register.assert_not_called()

    def test_password_with_authorization_reaches_transaction(self):
        self.linked_user()

        response = self.complete("A" * 43)

        self.assertEqual(response.status_code, 200)

        self.assertEqual(
            self.register.call_args.kwargs["registration_token"],
            "A" * 43,
        )

    def test_invalid_authorization_rejected(self):
        self.linked_user()

        self.register.side_effect = InvalidRegistrationAuthorization()

        self.assertEqual(
            self.complete("A" * 43).status_code,
            403,
        )

    def test_short_authorization_rejected(self):
        self.linked_user()

        self.assertEqual(self.complete("short").status_code, 403)
        self.register.assert_not_called()

    def test_invalid_authorization_characters_rejected(self):
        self.linked_user()

        self.assertEqual(
            self.complete("!" * 43).status_code,
            403,
        )

        self.register.assert_not_called()

    def test_other_provider_cannot_complete(self):
        self.linked_user()

        self.token["firebase"]["sign_in_provider"] = "anonymous"

        self.assertEqual(
            self.complete("A" * 43).status_code,
            403,
        )

    def test_phone_mismatch_cannot_complete(self):
        self.linked_user()
        self.user.phone_number = "+962780000000"

        self.assertEqual(
            self.complete("A" * 43).status_code,
            403,
        )

    def test_wrong_identity_cannot_complete(self):
        self.linked_user()
        self.user.email = "9999999999@rasd.invalid"

        self.assertEqual(
            self.complete("A" * 43).status_code,
            403,
        )

    def test_government_verification_still_required(self):
        self.linked_user()
        self.government.return_value = False

        self.assertEqual(
            self.complete("A" * 43).status_code,
            400,
        )

        self.register.assert_not_called()


class AuthorizationTransactionTests(unittest.TestCase):
    def setUp(self):
        self.db = MagicMock()
        self.transaction = MagicMock()
        self.db.transaction.return_value = self.transaction

        self.data = CompleteCitizenRegistrationRequest(
            firstName="Test",
            lastName="Citizen",
            nationalId="0123456789",
            dateOfBirth="2000-05-15",
            phoneNumber="+962790000000",
        )

        def mock(target, name, **options):
            item = patch.object(target, name, **options)
            result = item.start()
            self.addCleanup(item.stop)
            return result

        self.decorator = mock(
            store.firestore,
            "transactional",
            side_effect=lambda function: function,
        )

        self.read = mock(store, "read_authorization")
        self.write = mock(store, "_write_citizen")
        self.consume = mock(store, "consume_authorization")

    def register(self):
        store.register_citizen(
            self.db,
            "test-user",
            self.data,
            registration_token="A" * 43,
        )

    def test_authorization_checked_before_creation(self):
        order = []

        self.read.side_effect = lambda *args: (
            order.append("read") or MagicMock()
        )

        self.write.side_effect = lambda *args: order.append("write")

        self.consume.side_effect = lambda *args: order.append("consume")

        self.register()

        self.assertEqual(order, ["read", "write", "consume"])

    def test_same_transaction_for_all_operations(self):
        self.register()

        self.assertIs(
            self.read.call_args.args[0],
            self.transaction,
        )

        self.assertIs(
            self.write.call_args.args[0],
            self.transaction,
        )

        self.assertIs(
            self.consume.call_args.args[0],
            self.transaction,
        )

    def test_invalid_authorization_prevents_creation(self):
        self.read.side_effect = InvalidRegistrationAuthorization()

        with self.assertRaises(InvalidRegistrationAuthorization):
            self.register()

        self.write.assert_not_called()
        self.consume.assert_not_called()

    def test_conflict_preserves_authorization(self):
        self.write.side_effect = store.RegistrationConflict()

        with self.assertRaises(store.RegistrationConflict):
            self.register()

        self.consume.assert_not_called()

    def test_database_failure_preserves_authorization(self):
        self.write.side_effect = RuntimeError("unavailable")

        with self.assertRaises(RuntimeError):
            self.register()

        self.consume.assert_not_called()

    def test_existing_phone_flow_preserved(self):
        store.register_citizen(
            self.db,
            "test-user",
            self.data,
        )

        self.read.assert_not_called()
        self.write.assert_called_once()
        self.consume.assert_not_called()

    def test_authorization_consumed_once(self):
        self.register()

        self.consume.assert_called_once_with(
            self.transaction,
            self.read.return_value,
        )

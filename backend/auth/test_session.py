"""Offline authentication and role resolution tests."""

import unittest
from unittest.mock import patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from backend.auth.session import (
    router,
    resolve_account_role,
    verify_session_token,
)


ID = "9000000001"
UID = "synthetic-test-uid"


def profile(role):
    return {
        "nationalId": ID,
        "role": role,
        "accountStatus": "active",
    }


class RoleTests(unittest.TestCase):

    def denied(self, citizen, employee, national_id=ID):
        with self.assertRaises(HTTPException) as error:
            resolve_account_role(national_id, citizen, employee)

        self.assertEqual(error.exception.status_code, 403)

    def test_citizen(self):
        self.assertEqual(
            resolve_account_role(ID, profile("citizen"), None),
            "citizen",
        )

    def test_employee(self):
        self.assertEqual(
            resolve_account_role(ID, None, profile("employee")),
            "employee",
        )

    def test_unknown_account(self):
        self.denied(None, None)

    def test_duplicate_roles(self):
        self.denied(profile("citizen"), profile("employee"))

    def test_wrong_citizen_role(self):
        self.denied(profile("employee"), None)

    def test_wrong_employee_role(self):
        self.denied(None, profile("citizen"))

    def test_forged_admin_role(self):
        self.denied(None, profile("admin"))

    def test_citizen_id_mismatch(self):
        self.denied(profile("citizen"), None, "9000000002")

    def test_employee_id_mismatch(self):
        self.denied(None, profile("employee"), "9000000002")

    def test_missing_national_id(self):
        data = profile("citizen")
        del data["nationalId"]
        self.denied(data, None)

    def test_missing_role(self):
        data = profile("employee")
        del data["role"]
        self.denied(None, data)

    def test_missing_account_access(self):
        data = profile("citizen")
        del data["accountStatus"]
        self.denied(data, None)

    def test_existing_access_restriction(self):
        data = profile("employee")
        data["accountStatus"] = "inactive"
        self.denied(None, data)

    def test_short_id(self):
        self.denied(profile("citizen"), None, "123")

    def test_long_id(self):
        self.denied(profile("citizen"), None, "12345678901")

    def test_non_numeric_id(self):
        self.denied(profile("citizen"), None, "abcdefghij")

    def test_employee_prefix_rejected(self):
        self.denied(None, profile("employee"), "EMP-000001")

    def test_invalid_profile_structure(self):
        self.denied([], None)

    def test_role_not_inferred_from_extra_fields(self):
        data = profile("citizen")
        data["isAdmin"] = True
        data["employeeId"] = "fake"

        self.assertEqual(
            resolve_account_role(ID, data, None),
            "citizen",
        )


class TokenTests(unittest.TestCase):

    def reject(self, value):
        with self.assertRaises(HTTPException) as error:
            verify_session_token(value)

        self.assertEqual(error.exception.status_code, 401)

    def test_missing_header(self):
        self.reject(None)

    def test_empty_header(self):
        self.reject("")

    def test_wrong_auth_scheme(self):
        self.reject("Basic fake")

    def test_missing_token(self):
        self.reject("Bearer")

    def test_multiple_tokens(self):
        self.reject("Bearer one two")

    @patch("backend.auth.session.auth.verify_id_token")
    def test_invalid_token(self, verify):
        verify.side_effect = ValueError("invalid")
        self.reject("Bearer fake")

    @patch("backend.auth.session.auth.verify_id_token")
    def test_valid_token(self, verify):
        verify.return_value = {
            "uid": UID,
            "email": ID + "@rasd.invalid",
        }

        self.assertEqual(
            verify_session_token("Bearer synthetic"),
            (UID, ID),
        )

        verify.assert_called_once_with(
            "synthetic",
            check_revoked=True,
        )

    @patch("backend.auth.session.auth.verify_id_token")
    def test_invalid_email_mapping(self, verify):
        verify.return_value = {
            "uid": UID,
            "email": "test@example.com",
        }

        self.reject("Bearer fake")

    @patch("backend.auth.session.auth.verify_id_token")
    def test_missing_uid(self, verify):
        verify.return_value = {
            "email": ID + "@rasd.invalid",
        }

        self.reject("Bearer fake")

    @patch("backend.auth.session.auth.verify_id_token")
    def test_missing_email(self, verify):
        verify.return_value = {"uid": UID}
        self.reject("Bearer fake")


class SessionEndpointTests(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        app = FastAPI()
        app.include_router(router)
        cls.client = TestClient(app)

    def test_anonymous_denied(self):
        response = self.client.get("/auth/session")
        self.assertEqual(response.status_code, 401)

    @patch("backend.auth.session.load_account_profiles")
    @patch("backend.auth.session.verify_session_token")
    def test_citizen_endpoint(self, token, profiles):
        token.return_value = (UID, ID)
        profiles.return_value = (profile("citizen"), None)

        response = self.client.get(
            "/auth/session",
            headers={"Authorization": "Bearer synthetic"},
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["role"], "citizen")
        self.assertEqual(response.headers["cache-control"], "no-store")
        self.assertNotIn("nationalId", response.json())
        self.assertNotIn("password", response.json())

    @patch("backend.auth.session.load_account_profiles")
    @patch("backend.auth.session.verify_session_token")
    def test_employee_endpoint(self, token, profiles):
        token.return_value = (UID, ID)
        profiles.return_value = (None, profile("employee"))

        response = self.client.get(
            "/auth/session",
            headers={"Authorization": "Bearer synthetic"},
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json()["role"], "employee")

    @patch("backend.auth.session.load_account_profiles")
    @patch("backend.auth.session.verify_session_token")
    def test_conflicting_roles_denied(self, token, profiles):
        token.return_value = (UID, ID)
        profiles.return_value = (
            profile("citizen"),
            profile("employee"),
        )

        response = self.client.get(
            "/auth/session",
            headers={"Authorization": "Bearer synthetic"},
        )

        self.assertEqual(response.status_code, 403)

    @patch("backend.auth.session.load_account_profiles")
    @patch("backend.auth.session.verify_session_token")
    def test_client_cannot_choose_role(self, token, profiles):
        token.return_value = (UID, ID)
        profiles.return_value = (profile("citizen"), None)

        response = self.client.get(
            "/auth/session?role=employee",
            headers={"Authorization": "Bearer synthetic"},
        )

        self.assertEqual(response.json()["role"], "citizen")

    @patch("backend.auth.session.load_account_profiles")
    @patch("backend.auth.session.verify_session_token")
    def test_database_unavailable(self, token, profiles):
        token.return_value = (UID, ID)
        profiles.side_effect = RuntimeError("private error")

        response = self.client.get(
            "/auth/session",
            headers={"Authorization": "Bearer synthetic"},
        )

        self.assertEqual(response.status_code, 503)
        self.assertNotIn("private error", response.text)


if __name__ == "__main__":
    unittest.main()

import unittest
from unittest.mock import patch

from fastapi import FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError

from backend.auth import routes
from backend.auth.schemas import (
    CitizenRegistrationRequest,
    CompleteCitizenRegistrationRequest,
)


class RegistrationRequestTests(unittest.TestCase):
    def setUp(self):
        self.data = {
            "firstName": "Test",
            "lastName": "Citizen",
            "nationalId": "0123456789",
            "dateOfBirth": "2000-05-15",
        }

    def invalid(self, **changes):
        with self.assertRaises(ValidationError):
            CitizenRegistrationRequest(
                **{**self.data, **changes}
            )

    def test_valid_identity(self):
        request = CitizenRegistrationRequest(**self.data)
        self.assertEqual(request.nationalId, "0123456789")

    def test_arabic_names(self):
        data = dict(self.data)
        data["firstName"] = "\u0623\u062d\u0645\u062f"
        data["lastName"] = "\u0639\u0644\u064a"
        request = CitizenRegistrationRequest(**data)
        self.assertEqual(request.firstName, data["firstName"])

    def test_normalized_name(self):
        data = dict(self.data, firstName="  Test  ")
        self.assertEqual(
            CitizenRegistrationRequest(**data).firstName,
            "Test",
        )

    def test_empty_first_name(self):
        self.invalid(firstName="   ")

    def test_empty_last_name(self):
        self.invalid(lastName="   ")

    def test_short_id(self):
        self.invalid(nationalId="123456789")

    def test_long_id(self):
        self.invalid(nationalId="12345678901")

    def test_letters_in_id(self):
        self.invalid(nationalId="123456789A")

    def test_integer_id(self):
        self.invalid(nationalId=1234567890)

    def test_invalid_calendar_date(self):
        self.invalid(dateOfBirth="2025-02-30")

    def test_future_date(self):
        self.invalid(dateOfBirth="2999-01-01")

    def test_invalid_date_format(self):
        self.invalid(dateOfBirth="15/05/2000")

    def test_password_rejected(self):
        self.invalid(password="example-only")

    def test_confirmation_rejected(self):
        self.invalid(confirmPassword="example-only")

    def test_role_rejected(self):
        self.invalid(role="employee")

    def test_uid_rejected(self):
        self.invalid(uid="forged")

    def test_admin_rejected(self):
        self.invalid(admin=True)

    def test_completion_phone(self):
        request = CompleteCitizenRegistrationRequest(
            **self.data,
            phoneNumber="+962790000000",
        )
        self.assertEqual(request.phoneNumber, "+962790000000")

    def test_invalid_phone(self):
        with self.assertRaises(ValidationError):
            CompleteCitizenRegistrationRequest(
                **self.data,
                phoneNumber="invalid",
            )

    def test_completion_role_rejected(self):
        with self.assertRaises(ValidationError):
            CompleteCitizenRegistrationRequest(
                **self.data,
                phoneNumber="+962790000000",
                role="employee",
            )


class RegistrationEndpointTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(routes.router)
        self.client = TestClient(app)

        self.data = {
            "firstName": "Test",
            "lastName": "Citizen",
            "nationalId": "0123456789",
            "dateOfBirth": "2000-05-15",
        }

        government = patch.object(
            routes,
            "verify_government_citizen",
            return_value=True,
        )
        duplicate = patch.object(
            routes,
            "national_id_already_registered",
            return_value=False,
        )

        self.government = government.start()
        self.duplicate = duplicate.start()

        self.addCleanup(government.stop)
        self.addCleanup(duplicate.stop)
        self.addCleanup(self.client.close)

    def post(self, **changes):
        return self.client.post(
            "/auth/verify-citizen",
            json={**self.data, **changes},
        )

    def test_valid_identity(self):
        response = self.post()
        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["verified"])
        self.government.assert_called_once_with(
            national_id="0123456789",
            first_name="Test",
            last_name="Citizen",
            date_of_birth="2000-05-15",
        )

    def test_wrong_identity(self):
        self.government.return_value = False
        self.assertEqual(self.post().status_code, 400)

    def test_duplicate_identity(self):
        self.duplicate.return_value = True
        self.assertEqual(self.post().status_code, 400)

    def test_same_rejection_response(self):
        self.government.return_value = False
        first = self.post()
        self.government.return_value = True
        self.duplicate.return_value = True
        second = self.post()
        self.assertEqual(first.status_code, second.status_code)
        self.assertEqual(first.json(), second.json())

    def test_government_unavailable(self):
        self.government.side_effect = RuntimeError("internal")
        response = self.post()
        self.assertEqual(response.status_code, 503)
        self.assertNotIn("internal", response.text)

    def test_database_unavailable(self):
        self.duplicate.side_effect = RuntimeError("internal")
        self.assertEqual(self.post().status_code, 503)

    def test_invalid_request_skips_database(self):
        response = self.post(nationalId="bad")
        self.assertEqual(response.status_code, 422)
        self.government.assert_not_called()
        self.duplicate.assert_not_called()

    def test_sensitive_values_not_returned(self):
        response = self.post(password="private-test-value")
        self.assertEqual(response.status_code, 422)
        self.assertNotIn("private-test-value", response.text)
        self.assertNotIn("0123456789", response.text)

    def test_completion_rejects_forged_role(self):
        with patch.object(routes.auth, "verify_id_token") as verify:
            response = self.client.post(
                "/auth/complete-citizen",
                headers={"Authorization": "Bearer test"},
                json={
                    **self.data,
                    "phoneNumber": "+962790000000",
                    "role": "employee",
                },
            )
            self.assertEqual(response.status_code, 422)
            verify.assert_not_called()


if __name__ == "__main__":
    unittest.main()

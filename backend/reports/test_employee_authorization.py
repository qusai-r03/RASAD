import unittest
from unittest.mock import patch, MagicMock

from fastapi import HTTPException

from backend.reports.employee_authorization import (
    EmployeeIdentity,
    is_valid_city_id,
    verify_employee_token,
    validate_employee_profile,
    authorize_report_access,
    load_authorized_employee,
    load_authorized_report,
)


class EmployeeAuthorizationTests(unittest.TestCase):

    def setUp(self):
        self.profile = {
            "role": "employee",
            "accountStatus": "active",
            "cityId": "amman",
        }

        self.employee = EmployeeIdentity(
            uid="employee-001",
            city_id="amman",
        )

    def assert_denied(self, status, function, *args):
        with self.assertRaises(HTTPException) as context:
            function(*args)

        self.assertEqual(
            context.exception.status_code,
            status,
        )

    def test_valid_city_ids(self):
        for city in ("amman", "irbid", "al_salt", "al-salt"):
            self.assertTrue(is_valid_city_id(city))

    def test_invalid_city_ids(self):
        for city in (
            None, "", " ", "Amman",
            " amman", "amman ", "../amman",
            "amman/irbid", 123,
        ):
            self.assertFalse(is_valid_city_id(city))

    @patch(
        "backend.reports.employee_authorization.auth.verify_id_token"
    )
    def test_valid_token(self, verify):
        verify.return_value = {"uid": "employee-001"}

        result = verify_employee_token("valid-token")

        self.assertEqual(result, "employee-001")

        verify.assert_called_once_with(
            "valid-token",
            check_revoked=True,
        )

    @patch(
        "backend.reports.employee_authorization.auth.verify_id_token"
    )
    def test_invalid_or_revoked_token(self, verify):
        verify.side_effect = ValueError("Invalid token")

        self.assert_denied(
            401,
            verify_employee_token,
            "invalid-token",
        )

    def test_missing_token(self):
        self.assert_denied(
            401, verify_employee_token, ""
        )

    def test_active_employee(self):
        identity = validate_employee_profile(
            "employee-001", self.profile
        )

        self.assertEqual(identity, self.employee)

    def test_missing_employee(self):
        self.assert_denied(
            403,
            validate_employee_profile,
            "employee-001",
            None,
        )

    def test_citizen_cannot_act_as_employee(self):
        profile = {
            **self.profile,
            "role": "citizen",
        }

        self.assert_denied(
            403,
            validate_employee_profile,
            "citizen-001",
            profile,
        )

    def test_inactive_employee(self):
        profile = {
            **self.profile,
            "accountStatus": "inactive",
        }

        self.assert_denied(
            403,
            validate_employee_profile,
            "employee-001",
            profile,
        )

    def test_suspended_employee(self):
        profile = {
            **self.profile,
            "accountStatus": "suspended",
        }

        self.assert_denied(
            403,
            validate_employee_profile,
            "employee-001",
            profile,
        )

    def test_employee_without_city(self):
        profile = {
            **self.profile,
            "cityId": None,
        }

        self.assert_denied(
            403,
            validate_employee_profile,
            "employee-001",
            profile,
        )

    def test_same_city_report(self):
        report = {
            "reportId": "report-001",
            "cityId": "amman",
        }

        self.assertEqual(
            authorize_report_access(
                self.employee, report
            ),
            report,
        )

    def test_cross_city_report_denied(self):
        self.assert_denied(
            403,
            authorize_report_access,
            self.employee,
            {"cityId": "irbid"},
        )

    def test_unassigned_report_denied(self):
        self.assert_denied(
            403,
            authorize_report_access,
            self.employee,
            {"cityId": None},
        )

    def test_legacy_municipality_fallback_denied(self):
        self.assert_denied(
            403,
            authorize_report_access,
            self.employee,
            {"municipalityId": "amman"},
        )

    def test_missing_report(self):
        self.assert_denied(
            404,
            authorize_report_access,
            self.employee,
            None,
        )

    def test_employee_loaded_inside_transaction(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = (
            db.collection.return_value.document.return_value
        )

        reference.get.return_value.exists = True
        reference.get.return_value.to_dict.return_value = (
            self.profile
        )

        identity = load_authorized_employee(
            db, "employee-001", transaction
        )

        self.assertEqual(identity, self.employee)

        reference.get.assert_called_once_with(
            transaction=transaction
        )

    def test_report_loaded_inside_transaction(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = (
            db.collection.return_value.document.return_value
        )

        reference.get.return_value.exists = True
        reference.get.return_value.to_dict.return_value = {
            "cityId": "amman"
        }

        _, report = load_authorized_report(
            db,
            self.employee,
            "report-001",
            transaction,
        )

        self.assertEqual(report["cityId"], "amman")

        reference.get.assert_called_once_with(
            transaction=transaction
        )


if __name__ == "__main__":
    unittest.main()

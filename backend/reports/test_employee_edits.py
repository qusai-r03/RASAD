import unittest

from datetime import datetime, timezone
from unittest.mock import MagicMock, patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from firebase_admin import firestore

from backend.reports.employee_edits import (
    AUDITED_FIELDS,
    apply_edit,
    audited_values,
    build_audit,
    build_changes,
    validate_edit,
)

from backend.reports.employee_edit_routes import router


MODULE = "backend.reports.employee_edit_routes"


class EmployeeEditTests(unittest.TestCase):

    def setUp(self):
        self.report = {
            "citizenId": "citizen1",
            "cityId": "amman",
            "reviewStatus": "approved",
            "status": "pending",
            "category": "garbage",
            "officialCategory": "pothole",
            "priority": "medium",
            "workStartedAt": None,
            "resolvedAt": None,
            "citizenConfirmedAt": None,
        }

    def denied(self, function, code, *args):
        with self.assertRaises(HTTPException) as result:
            function(*args)

        self.assertEqual(result.exception.status_code, code)

    def test_valid_priorities(self):
        for priority in ("low", "medium", "high"):
            validate_edit("priority", priority)

    def test_valid_categories(self):
        for category in (
            "pothole",
            "garbage",
            "damaged_sidewalk",
            "stray_dogs",
        ):
            validate_edit("officialCategory", category)

    def test_invalid_priority(self):
        self.denied(validate_edit, 400, "priority", "critical")

    def test_invalid_category(self):
        self.denied(validate_edit, 400, "officialCategory", "other")

    def test_invalid_status(self):
        self.denied(validate_edit, 400, "status", "pending")

    def test_role_edit_denied(self):
        self.denied(validate_edit, 400, "role", "employee")

    def test_city_edit_denied(self):
        self.denied(validate_edit, 400, "cityId", "irbid")

    def test_non_string_denied(self):
        self.denied(validate_edit, 400, "priority", ["high"])

    def test_pending_review_denied(self):
        self.report["reviewStatus"] = "pending"

        self.denied(
            build_changes, 409,
            self.report, "priority", "high"
        )

    def test_rejected_report_denied(self):
        self.report["reviewStatus"] = "rejected"

        self.denied(
            build_changes, 409,
            self.report, "priority", "high"
        )

    def test_unchanged_value_denied(self):
        self.denied(
            build_changes, 409,
            self.report, "priority", "medium"
        )

    def test_priority_update(self):
        result = build_changes(
            self.report, "priority", "high"
        )

        self.assertEqual(result, {"priority": "high"})

    def test_original_category_preserved(self):
        result = build_changes(
            self.report,
            "officialCategory",
            "stray_dogs",
        )

        self.assertEqual(
            result,
            {"officialCategory": "stray_dogs"},
        )

        self.assertEqual(self.report["category"], "garbage")
        self.assertNotIn("category", result)

    def test_start_work(self):
        result = build_changes(
            self.report, "status", "in_progress"
        )

        self.assertEqual(result["status"], "in_progress")

        self.assertIs(
            result["workStartedAt"],
            firestore.SERVER_TIMESTAMP,
        )

    def test_skip_work_denied(self):
        self.denied(
            build_changes, 409,
            self.report, "status", "resolved"
        )

    def test_duplicate_start_denied(self):
        self.report["workStartedAt"] = datetime.now(timezone.utc)

        self.denied(
            build_changes, 409,
            self.report, "status", "in_progress"
        )

    def test_valid_resolution(self):
        self.report["status"] = "in_progress"
        self.report["workStartedAt"] = datetime.now(timezone.utc)

        result = build_changes(
            self.report, "status", "resolved"
        )

        self.assertEqual(result["status"], "resolved")

        self.assertIs(
            result["resolvedAt"],
            firestore.SERVER_TIMESTAMP,
        )

    def test_resolution_without_start_denied(self):
        self.report["status"] = "in_progress"

        self.denied(
            build_changes, 409,
            self.report, "status", "resolved"
        )

    def test_invalid_start_timestamp_denied(self):
        self.report["status"] = "in_progress"
        self.report["workStartedAt"] = "yesterday"

        self.denied(
            build_changes, 409,
            self.report, "status", "resolved"
        )

    def test_direct_reopening_denied(self):
        self.report["status"] = "resolved"

        self.denied(
            build_changes, 409,
            self.report, "status", "in_progress"
        )

    def test_inconsistent_timestamps_denied(self):
        self.report["resolvedAt"] = datetime.now(timezone.utc)

        self.denied(
            build_changes, 409,
            self.report, "status", "in_progress"
        )

    def test_audit_fields(self):
        values = audited_values(self.report)

        self.assertEqual(set(values), set(AUDITED_FIELDS))
        self.assertEqual(len(values), 6)

    def test_priority_audit(self):
        event = build_audit(
            "r1", "e1", self.report,
            "priority", {"priority": "high"}
        )

        self.assertEqual(event["actorUid"], "e1")
        self.assertEqual(event["cityId"], "amman")
        self.assertEqual(event["reportId"], "r1")
        self.assertEqual(event["action"], "priority_changed")
        self.assertEqual(event["oldValues"]["priority"], "medium")
        self.assertEqual(event["newValues"]["priority"], "high")

        self.assertIs(
            event["createdAt"],
            firestore.SERVER_TIMESTAMP,
        )

    def test_category_audit(self):
        event = build_audit(
            "r1", "e1", self.report,
            "officialCategory",
            {"officialCategory": "stray_dogs"},
        )

        self.assertEqual(event["action"], "category_corrected")
        self.assertEqual(
            event["oldValues"]["officialCategory"],
            "pothole",
        )

    def test_status_audit(self):
        changes = build_changes(
            self.report, "status", "in_progress"
        )

        event = build_audit(
            "r1", "e1", self.report,
            "status", changes,
        )

        self.assertEqual(event["action"], "resolution_changed")
        self.assertEqual(event["oldValues"]["status"], "pending")

        self.assertEqual(
            event["newValues"]["status"],
            "in_progress",
        )

    def prepare_database(self, city="amman", status="active"):
        db = MagicMock()

        employee = MagicMock()
        employee.exists = True
        employee.to_dict.return_value = {
            "role": "employee",
            "cityId": city,
            "accountStatus": status,
        }

        report_snapshot = MagicMock()
        report_snapshot.exists = True
        report_snapshot.to_dict.return_value = self.report

        employees = MagicMock()
        reports = MagicMock()

        employees.document.return_value.get.return_value = employee

        reference = reports.document.return_value
        reference.get.return_value = report_snapshot

        audit = reference.collection.return_value.document.return_value
        audit.id = "A" * 20

        db.collection.side_effect = {
            "employees": employees,
            "reports": reports,
        }.__getitem__

        return db, reference, audit

    def test_atomic_update_and_audit(self):
        db, reference, audit = self.prepare_database()
        transaction = MagicMock()

        result = apply_edit(
            transaction, db, "e1", "r1", "priority", "high"
        )

        transaction.update.assert_called_once_with(
            reference,
            {"priority": "high", "lastAuditId": audit.id},
        )

        transaction.create.assert_called_once()

        self.assertEqual(result["auditId"], audit.id)

        event = transaction.create.call_args.args[1]

        self.assertEqual(event["actorUid"], "e1")
        self.assertEqual(event["action"], "priority_changed")

        reference.get.assert_called_once_with(
            transaction=transaction
        )

    def test_cross_city_denied(self):
        db, _, _ = self.prepare_database(city="irbid")
        transaction = MagicMock()

        self.denied(
            apply_edit, 403,
            transaction, db, "e1", "r1", "priority", "high"
        )

        transaction.update.assert_not_called()
        transaction.create.assert_not_called()

    def test_suspended_employee_denied(self):
        db, _, _ = self.prepare_database(status="suspended")
        transaction = MagicMock()

        self.denied(
            apply_edit, 403,
            transaction, db, "e1", "r1", "priority", "high"
        )

        transaction.update.assert_not_called()
        transaction.create.assert_not_called()

    def test_inactive_employee_denied(self):
        db, _, _ = self.prepare_database(status="inactive")
        transaction = MagicMock()

        self.denied(
            apply_edit, 403,
            transaction, db, "e1", "r1", "priority", "high"
        )

        transaction.update.assert_not_called()
        transaction.create.assert_not_called()


class EmployeeEditApiTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.headers = {
            "Authorization": "Bearer test-token"
        }

    def request(self, endpoint, payload):
        with patch(
            MODULE + ".verify_employee_token",
            return_value="e1",
        ), patch(
            MODULE + ".firestore.client"
        ), patch(
            MODULE + ".edit_complaint",
            return_value={"success": True},
        ) as edit:

            response = self.client.patch(
                "/reports/r1/" + endpoint,
                json=payload,
                headers=self.headers,
            )

            return response, edit

    def test_missing_token_denied(self):
        response = self.client.patch(
            "/reports/r1/priority",
            json={"priority": "high"},
        )

        self.assertIn(response.status_code, (401, 403))

    def test_priority_endpoint(self):
        response, edit = self.request(
            "priority", {"priority": "high"}
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(edit.call_args.kwargs["uid"], "e1")
        self.assertEqual(edit.call_args.kwargs["field"], "priority")
        self.assertEqual(edit.call_args.kwargs["value"], "high")

    def test_category_endpoint(self):
        response, edit = self.request(
            "category", {"officialCategory": "garbage"}
        )

        self.assertEqual(response.status_code, 200)

        self.assertEqual(
            edit.call_args.kwargs["field"],
            "officialCategory",
        )

    def test_status_endpoint(self):
        response, edit = self.request(
            "status", {"status": "in_progress"}
        )

        self.assertEqual(response.status_code, 200)
        self.assertEqual(edit.call_args.kwargs["field"], "status")

    def test_forged_employee_id_denied(self):
        response, edit = self.request(
            "priority",
            {"priority": "high", "employeeId": "other"},
        )

        self.assertEqual(response.status_code, 422)
        edit.assert_not_called()

    def test_forged_city_denied(self):
        response, edit = self.request(
            "category",
            {"officialCategory": "garbage", "cityId": "irbid"},
        )

        self.assertEqual(response.status_code, 422)
        edit.assert_not_called()

    def test_forged_audit_denied(self):
        response, edit = self.request(
            "status",
            {"status": "resolved", "lastAuditId": "fake"},
        )

        self.assertEqual(response.status_code, 422)
        edit.assert_not_called()

    def test_invalid_priority_denied(self):
        response, edit = self.request(
            "priority", {"priority": "critical"}
        )

        self.assertEqual(response.status_code, 422)
        edit.assert_not_called()

    def test_original_category_edit_denied(self):
        response, edit = self.request(
            "category", {"category": "garbage"}
        )

        self.assertEqual(response.status_code, 422)
        edit.assert_not_called()

    def test_invalid_status_denied(self):
        response, edit = self.request(
            "status", {"status": "pending"}
        )

        self.assertEqual(response.status_code, 422)
        edit.assert_not_called()

    def test_invalid_token_denied(self):
        with patch(
            MODULE + ".verify_employee_token",
            side_effect=HTTPException(401, "Invalid token"),
        ), patch(
            MODULE + ".edit_complaint"
        ) as edit:

            response = self.client.patch(
                "/reports/r1/priority",
                headers=self.headers,
                json={"priority": "high"},
            )

            self.assertEqual(response.status_code, 401)
            edit.assert_not_called()


if __name__ == "__main__":
    unittest.main()

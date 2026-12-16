import unittest
from unittest.mock import MagicMock, patch

from fastapi import HTTPException
from firebase_admin import firestore

from backend.reports.employee_authorization import EmployeeIdentity

from backend.reports.employee_review import (
    validate_review_input,
    validate_review_state,
    prepare_review_changes,
    review_complaint,
)


class EmployeeReviewTests(unittest.TestCase):

    def setUp(self):
        self.uid = "employee-001"

        self.report = {
            "reportId": "report-001",
            "citizenId": "citizen-001",
            "cityId": "amman",
            "category": "garbage",
            "description": "Original citizen description",
            "latitude": 31.9539,
            "longitude": 35.9106,
            "status": "pending",
            "priority": "medium",
        }

    def assert_denied(self, status, function, *args, **kwargs):
        with self.assertRaises(HTTPException) as context:
            function(*args, **kwargs)

        self.assertEqual(
            context.exception.status_code,
            status,
        )

    def test_valid_approval(self):
        fields = validate_review_input(
            "approved", "pothole", "high"
        )

        self.assertEqual(fields["officialCategory"], "pothole")
        self.assertEqual(fields["priority"], "high")
        self.assertIsNone(fields["rejectionReason"])

    def test_invalid_decision(self):
        self.assert_denied(
            400, validate_review_input, "completed"
        )

    def test_invalid_category(self):
        self.assert_denied(
            400, validate_review_input,
            "approved", "unknown", "high"
        )

    def test_invalid_priority(self):
        self.assert_denied(
            400, validate_review_input,
            "approved", "pothole", "critical"
        )

    def test_missing_approval_category(self):
        self.assert_denied(
            400, validate_review_input,
            "approved", None, "high"
        )

    def test_approval_with_rejection_reason(self):
        self.assert_denied(
            400, validate_review_input,
            "approved", "pothole", "high", "Reason"
        )

    def test_valid_rejection(self):
        fields = validate_review_input(
            "rejected",
            rejection_reason="  Duplicate complaint  ",
        )

        self.assertEqual(
            fields["rejectionReason"],
            "Duplicate complaint",
        )

    def test_missing_rejection_reason(self):
        self.assert_denied(
            400, validate_review_input, "rejected"
        )

    def test_blank_rejection_reason(self):
        self.assert_denied(
            400, validate_review_input,
            "rejected",
            rejection_reason="   ",
        )

    def test_rejection_reason_too_long(self):
        self.assert_denied(
            400, validate_review_input,
            "rejected",
            rejection_reason="x" * 501,
        )

    def test_rejection_cannot_change_category(self):
        self.assert_denied(
            400, validate_review_input,
            "rejected", "pothole", None, "Duplicate"
        )

    def test_rejection_cannot_change_priority(self):
        self.assert_denied(
            400, validate_review_input,
            "rejected", None, "high", "Duplicate"
        )

    def test_pending_report_can_be_reviewed(self):
        validate_review_state(self.report)

    def test_approved_report_cannot_be_reviewed_again(self):
        report = {
            **self.report,
            "reviewStatus": "approved",
        }

        self.assert_denied(
            409, validate_review_state, report
        )

    def test_rejected_report_cannot_be_reviewed_again(self):
        report = {
            **self.report,
            "reviewStatus": "rejected",
        }

        self.assert_denied(
            409, validate_review_state, report
        )

    def test_in_progress_report_cannot_be_reviewed(self):
        report = {
            **self.report,
            "status": "in_progress",
        }

        self.assert_denied(
            409, validate_review_state, report
        )

    def test_existing_reviewer_metadata_denied(self):
        report = {
            **self.report,
            "reviewedBy": "another-employee",
        }

        self.assert_denied(
            409, validate_review_state, report
        )

    def test_approval_preserves_original_fields(self):
        fields = validate_review_input(
            "approved", "pothole", "high"
        )

        changes, audit = prepare_review_changes(
            self.uid, self.report, "approved", fields
        )

        updated = {**self.report, **changes}

        for key in (
            "citizenId", "category", "description",
            "latitude", "longitude", "cityId", "status",
        ):
            self.assertEqual(
                updated[key], self.report[key]
            )

        self.assertEqual(
            updated["officialCategory"], "pothole"
        )

    def test_approval_audit_values(self):
        fields = validate_review_input(
            "approved", "pothole", "high"
        )

        changes, audit = prepare_review_changes(
            self.uid, self.report, "approved", fields
        )

        self.assertEqual(
            audit["action"], "complaint_approved"
        )
        self.assertEqual(audit["actorUid"], self.uid)
        self.assertEqual(audit["cityId"], "amman")
        self.assertEqual(
            audit["oldValues"]["priority"], "medium"
        )
        self.assertEqual(
            audit["newValues"]["priority"], "high"
        )
        self.assertEqual(
            audit["createdAt"],
            firestore.SERVER_TIMESTAMP,
        )

    def test_rejection_preserves_priority_and_category(self):
        fields = validate_review_input(
            "rejected",
            rejection_reason="Duplicate report",
        )

        changes, audit = prepare_review_changes(
            self.uid, self.report, "rejected", fields
        )

        self.assertNotIn("priority", changes)
        self.assertNotIn("officialCategory", changes)

        self.assertEqual(
            audit["action"], "complaint_rejected"
        )
        self.assertEqual(
            audit["newValues"]["rejectionReason"],
            "Duplicate report",
        )

    def test_invalid_report_id(self):
        self.assert_denied(
            400,
            review_complaint,
            MagicMock(),
            self.uid,
            "../report",
            "approved",
            "pothole",
            "high",
        )

    @patch("backend.reports.employee_review.firestore.transactional")
    @patch("backend.reports.employee_review.load_authorized_employee")
    @patch("backend.reports.employee_review.load_authorized_report")
    def test_atomic_review_and_audit(
        self, load_report, load_employee, transactional
    ):
        transactional.side_effect = lambda function: function

        db = MagicMock()
        transaction = db.transaction.return_value
        reference = MagicMock()

        load_employee.return_value = EmployeeIdentity(
            self.uid, "amman"
        )
        load_report.return_value = (
            reference, self.report
        )

        audit_reference = (
            reference.collection.return_value
            .document.return_value
        )

        audit_reference.get.return_value.exists = False

        result = review_complaint(
            db, self.uid, "report-001",
            "approved", "pothole", "high",
        )

        self.assertTrue(result["success"])

        transaction.update.assert_called_once()
        transaction.create.assert_called_once()

        self.assertEqual(
            transaction.update.call_args.args[1]["reviewStatus"],
            "approved",
        )

        self.assertEqual(
            transaction.create.call_args.args[1]["action"],
            "complaint_approved",
        )

        load_employee.assert_called_once_with(
            db, self.uid, transaction
        )

        audit_reference.get.assert_called_once_with(
            transaction=transaction
        )

    @patch("backend.reports.employee_review.firestore.transactional")
    @patch("backend.reports.employee_review.load_authorized_employee")
    @patch("backend.reports.employee_review.load_authorized_report")
    def test_existing_audit_prevents_duplicate_review(
        self, load_report, load_employee, transactional
    ):
        transactional.side_effect = lambda function: function

        db = MagicMock()
        reference = MagicMock()

        load_employee.return_value = EmployeeIdentity(
            self.uid, "amman"
        )
        load_report.return_value = (
            reference, self.report
        )

        reference.collection.return_value.document.return_value.get.return_value.exists = True

        self.assert_denied(
            409,
            review_complaint,
            db, self.uid, "report-001",
            "approved", "pothole", "high",
        )

        db.transaction.return_value.update.assert_not_called()
        db.transaction.return_value.create.assert_not_called()


if __name__ == "__main__":
    unittest.main()

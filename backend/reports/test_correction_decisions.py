import unittest

from datetime import datetime, timezone
from unittest.mock import MagicMock, patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from firebase_admin import firestore

from backend.reports.correction_decisions import (
    apply_decision,
    build_decision,
    validate_decision,
    validate_request_id,
)

from backend.reports.correction_decision_routes import router


MODULE = "backend.reports.correction_decision_routes"
AUTH_MODULE = "backend.reports.employee_edit_routes"

RID = "r1"
QID = "A" * 20


class DecisionTests(unittest.TestCase):

    def setUp(self):
        self.now = datetime.now(timezone.utc)

        self.report = {
            "citizenId": "c1",
            "cityId": "amman",
            "reviewStatus": "approved",
            "status": "resolved",
            "resolvedAt": self.now,
            "citizenConfirmedAt": self.now,
            "workStartedAt": self.now,
            "category": "garbage",
            "officialCategory": "pothole",
            "priority": "high",
        }

        self.correction = {
            "reportId": RID,
            "citizenId": "c1",
            "status": "pending",
            "reasonType": "incorrect_status",
            "reason": "Complaint remains unresolved",
            "hasImage": True,
            "imageFormat": "jpg",
            "imagePublicId": f"rasd/corrections/{RID}/{QID}",
        }

    def build(self, decision="accepted", note=None, reopen=False):
        return build_decision(
            RID,
            QID,
            "e1",
            self.report,
            self.correction,
            decision,
            note,
            reopen,
        )

    def denied(self, code, function, *args):
        with self.assertRaises(HTTPException) as result:
            function(*args)

        self.assertEqual(result.exception.status_code, code)

    def test_acceptance(self):
        update, parent, audit = self.build()

        self.assertEqual(update["status"], "accepted")
        self.assertEqual(update["decidedBy"], "e1")
        self.assertIsNone(update["decisionReason"])
        self.assertFalse(update["reopened"])
        self.assertEqual(parent, {})
        self.assertEqual(audit["action"], "correction_accepted")

    def test_rejection(self):
        update, parent, audit = self.build(
            "rejected", "  Insufficient evidence  "
        )

        self.assertEqual(update["status"], "rejected")
        self.assertEqual(
            update["decisionReason"],
            "Insufficient evidence",
        )

        self.assertEqual(parent, {})
        self.assertEqual(audit["action"], "correction_rejected")

    def test_missing_rejection_reason(self):
        self.denied(400, self.build, "rejected")

    def test_blank_rejection_reason(self):
        self.denied(400, self.build, "rejected", "   ")

    def test_oversized_reason(self):
        self.denied(400, self.build, "rejected", "x" * 501)

    def test_maximum_reason(self):
        self.build("rejected", "x" * 500)

    def test_invalid_decision(self):
        self.denied(400, self.build, "approved")

    def test_invalid_reopening_type(self):
        self.denied(
            400, validate_decision,
            "accepted", None, "true"
        )

    def test_invalid_request_id(self):
        for value in ("", "../test", "short", "a" * 21):
            with self.subTest(value=value):
                self.denied(400, validate_request_id, value)

    def test_duplicate_decision(self):
        self.correction["status"] = "accepted"
        self.denied(409, self.build)

    def test_previous_rejection(self):
        self.correction["status"] = "rejected"
        self.denied(409, self.build)

    def test_mismatched_report(self):
        self.correction["reportId"] = "other"
        self.denied(409, self.build)

    def test_mismatched_citizen(self):
        self.correction["citizenId"] = "other"
        self.denied(409, self.build)

    def test_missing_owner(self):
        self.report.pop("citizenId")
        self.correction.pop("citizenId")
        self.denied(409, self.build)

    def test_unknown_reason_type(self):
        self.correction["reasonType"] = "invalid"
        self.denied(409, self.build)

    def test_valid_reopening(self):
        update, parent, audit = self.build(
            "accepted", None, True
        )

        self.assertTrue(update["reopened"])
        self.assertEqual(parent["status"], "in_progress")
        self.assertIsNone(parent["resolvedAt"])
        self.assertIsNone(parent["citizenConfirmedAt"])
        self.assertEqual(parent["lastCorrectionRequestId"], QID)

        self.assertEqual(
            audit["oldValues"]["complaintStatus"],
            "resolved",
        )

        self.assertEqual(
            audit["newValues"]["complaintStatus"],
            "in_progress",
        )

    def test_rejected_reopening_denied(self):
        self.denied(
            400, self.build,
            "rejected", "Invalid evidence", True
        )

    def test_location_reopening_denied(self):
        self.correction["reasonType"] = "incorrect_location"
        self.denied(409, self.build, "accepted", None, True)

    def test_category_reopening_denied(self):
        self.correction["reasonType"] = "incorrect_category"
        self.denied(409, self.build, "accepted", None, True)

    def test_other_reopening_denied(self):
        self.correction["reasonType"] = "other"
        self.denied(409, self.build, "accepted", None, True)

    def test_unapproved_reopening_denied(self):
        self.report["reviewStatus"] = "pending"
        self.denied(409, self.build, "accepted", None, True)

    def test_unresolved_reopening_denied(self):
        self.report["status"] = "in_progress"
        self.denied(409, self.build, "accepted", None, True)

    def test_missing_resolution_timestamp(self):
        self.report["resolvedAt"] = None
        self.denied(409, self.build, "accepted", None, True)

    def test_invalid_resolution_timestamp(self):
        self.report["resolvedAt"] = "yesterday"
        self.denied(409, self.build, "accepted", None, True)

    def test_image_metadata_preserved(self):
        original = self.correction.copy()

        update, _, _ = self.build()

        self.assertEqual(original, self.correction)

        for key in ("hasImage", "imageFormat", "imagePublicId"):
            self.assertNotIn(key, update)

    def test_legacy_correction(self):
        for key in ("hasImage", "imageFormat", "imagePublicId"):
            self.correction.pop(key)

        update, _, _ = self.build()
        self.assertEqual(update["status"], "accepted")

    def test_original_fields_preserved(self):
        original = self.report.copy()

        _, parent, _ = self.build("accepted", None, True)

        self.assertEqual(original, self.report)

        self.assertEqual(
            set(parent),
            {
                "status",
                "resolvedAt",
                "citizenConfirmedAt",
                "lastCorrectionRequestId",
            },
        )

    def test_audit_contract(self):
        update, _, audit = self.build()

        self.assertEqual(
            set(audit),
            {
                "reportId",
                "requestId",
                "actorUid",
                "cityId",
                "action",
                "oldValues",
                "newValues",
                "createdAt",
            },
        )

        self.assertEqual(audit["actorUid"], "e1")
        self.assertEqual(audit["cityId"], "amman")
        self.assertEqual(audit["reportId"], RID)
        self.assertEqual(audit["requestId"], QID)

        self.assertIs(
            audit["createdAt"],
            firestore.SERVER_TIMESTAMP,
        )

        self.assertIs(
            update["decidedAt"],
            firestore.SERVER_TIMESTAMP,
        )

        self.assertEqual(
            audit["oldValues"]["requestStatus"],
            "pending",
        )

        self.assertEqual(
            audit["newValues"]["requestStatus"],
            "accepted",
        )

    def test_no_automatic_category_change(self):
        self.correction["reasonType"] = "incorrect_category"

        _, parent, _ = self.build()

        self.assertEqual(parent, {})

    def test_no_automatic_location_change(self):
        self.correction["reasonType"] = "incorrect_location"

        _, parent, _ = self.build()

        self.assertEqual(parent, {})

    def database(self, city="amman", status="active"):
        db = MagicMock()

        employees = MagicMock()
        reports = MagicMock()

        db.collection.side_effect = {
            "employees": employees,
            "reports": reports,
            "reportAlertJobs": MagicMock(),
        }.__getitem__

        profile = employees.document.return_value.get.return_value

        profile.exists = True
        profile.to_dict.return_value = {
            "role": "employee",
            "cityId": city,
            "accountStatus": status,
        }

        report = reports.document.return_value

        report.get.return_value.exists = True
        report.get.return_value.to_dict.return_value = self.report

        request = report.collection.return_value.document.return_value

        request.get.return_value.exists = True
        request.get.return_value.to_dict.return_value = self.correction

        audit = request.collection.return_value.document.return_value
        audit.get.return_value.exists = False

        return db, report, request, audit

    def test_atomic_acceptance(self):
        db, report, request, audit = self.database()
        tx = MagicMock()

        result = apply_decision(
            tx, db, "e1", RID, QID, "accepted"
        )

        self.assertTrue(result["success"])
        tx.update.assert_called_once()
        tx.create.assert_called_once()

        self.assertIs(tx.update.call_args.args[0], request)
        self.assertIs(tx.create.call_args.args[0], audit)

        request.get.assert_called_once_with(transaction=tx)
        audit.get.assert_called_once_with(transaction=tx)

    def test_atomic_reopening(self):
        db, report, request, audit = self.database()
        tx = MagicMock()

        result = apply_decision(
            tx, db, "e1", RID, QID,
            "accepted", None, True
        )

        self.assertTrue(result["reopened"])
        self.assertEqual(tx.update.call_count, 2)
        tx.create.assert_called_once()

        self.assertIs(
            tx.update.call_args_list[1].args[0],
            report,
        )

    def test_existing_audit_denied(self):
        db, _, _, audit = self.database()
        audit.get.return_value.exists = True
        tx = MagicMock()

        self.denied(
            409, apply_decision,
            tx, db, "e1", RID, QID, "accepted"
        )

        tx.update.assert_not_called()
        tx.create.assert_not_called()

    def test_missing_request_denied(self):
        db, _, request, _ = self.database()
        request.get.return_value.exists = False
        tx = MagicMock()

        self.denied(
            404, apply_decision,
            tx, db, "e1", RID, QID, "accepted"
        )

        tx.update.assert_not_called()

    def test_cross_city_denied(self):
        db, _, _, _ = self.database(city="irbid")
        tx = MagicMock()

        self.denied(
            403, apply_decision,
            tx, db, "e1", RID, QID, "accepted"
        )

        tx.update.assert_not_called()
        tx.create.assert_not_called()

    def test_inactive_employee_denied(self):
        db, _, _, _ = self.database(status="inactive")
        tx = MagicMock()

        self.denied(
            403, apply_decision,
            tx, db, "e1", RID, QID, "accepted"
        )

        tx.update.assert_not_called()

    def test_suspended_employee_denied(self):
        db, _, _, _ = self.database(status="suspended")
        tx = MagicMock()

        self.denied(
            403, apply_decision,
            tx, db, "e1", RID, QID, "accepted"
        )

        tx.update.assert_not_called()


class DecisionApiTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)

        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.url = (
            f"/reports/{RID}/correction-requests/{QID}/decision"
        )

        self.headers = {
            "Authorization": "Bearer test-token"
        }

    def request(self, payload):
        with patch(
            AUTH_MODULE + ".verify_employee_token",
            return_value="e1",
        ), patch(
            MODULE + ".firestore.client"
        ), patch(
            MODULE + ".decide_correction",
            return_value={"success": True},
        ) as service:

            response = self.client.post(
                self.url,
                json=payload,
                headers=self.headers,
            )

            return response, service

    def test_missing_token(self):
        response = self.client.post(
            self.url,
            json={"decision": "accepted"},
        )

        self.assertIn(response.status_code, (401, 403))

    def test_accept_endpoint(self):
        response, service = self.request({
            "decision": "accepted"
        })

        self.assertEqual(response.status_code, 200)

        args = service.call_args.kwargs

        self.assertEqual(args["uid"], "e1")
        self.assertEqual(args["decision"], "accepted")
        self.assertEqual(args["request_id"], QID)
        self.assertFalse(args["reopen_resolved"])

    def test_rejection_endpoint(self):
        response, service = self.request({
            "decision": "rejected",
            "decisionReason": "Insufficient evidence",
        })

        self.assertEqual(response.status_code, 200)

        self.assertEqual(
            service.call_args.kwargs["decision_reason"],
            "Insufficient evidence",
        )

    def test_reopening_endpoint(self):
        response, service = self.request({
            "decision": "accepted",
            "reopenResolved": True,
        })

        self.assertEqual(response.status_code, 200)
        self.assertTrue(
            service.call_args.kwargs["reopen_resolved"]
        )

    def test_invalid_decision(self):
        response, service = self.request({
            "decision": "approved"
        })

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()

    def test_forged_fields_denied(self):
        for field in (
            "employeeId",
            "citizenId",
            "cityId",
            "actorUid",
            "decidedAt",
            "imagePublicId",
            "reasonType",
            "reportId",
            "status",
        ):
            with self.subTest(field=field):
                response, service = self.request({
                    "decision": "accepted",
                    field: "forged",
                })

                self.assertEqual(response.status_code, 422)
                service.assert_not_called()

    def test_invalid_boolean(self):
        response, service = self.request({
            "decision": "accepted",
            "reopenResolved": "true",
        })

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()

    def test_oversized_reason(self):
        response, service = self.request({
            "decision": "rejected",
            "decisionReason": "x" * 501,
        })

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()


if __name__ == "__main__":
    unittest.main()

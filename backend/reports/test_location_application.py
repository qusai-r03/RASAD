import unittest
from datetime import datetime, timezone
from unittest.mock import MagicMock, patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from backend.reports.location_application import apply_location_proposal
from backend.reports.location_validation import build_validation
from backend.reports.location_validation_routes import router


MODULE = "backend.reports.location_application"
ROUTES = "backend.reports.location_validation_routes"
AUTH = "backend.reports.employee_edit_routes"

RID = "report1"
PID = "A" * 20


class LocationApplicationTests(unittest.TestCase):

    def setUp(self):
        self.report = {
            "citizenId": "c1",
            "cityId": "amman",
            "cityName": "Amman",
            "areaId": "original_area",
            "areaName": "Original Area",
            "latitude": 31.9539,
            "longitude": 35.9106,
            "reviewStatus": "approved",
            "status": "pending",
            "category": "pothole",
        }

        self.proposal = {
            "reportId": RID,
            "actorUid": "e1",
            "cityId": "amman",
            "originalLatitude": 31.9539,
            "originalLongitude": 35.9106,
            "proposedLatitude": 31.96,
            "proposedLongitude": 35.92,
            "status": "pending_geographic_validation",
            "reason": "Incorrect map pin",
            "createdAt": datetime.now(timezone.utc),
        }

        self.assignment = {
            "cityId": "amman",
            "cityName": "Amman",
            "areaId": None,
            "areaName": None,
        }

        self.validation = build_validation(
            RID, PID, "e1", self.report,
            self.proposal, self.assignment, None
        )

        self.profile = {
            "role": "employee",
            "cityId": "amman",
            "accountStatus": "active",
        }

        self.db = MagicMock()
        self.employee_ref = MagicMock()
        self.report_ref = MagicMock()
        self.proposal_ref = MagicMock()
        self.validation_ref = MagicMock()
        self.audit_ref = MagicMock()

        employees = MagicMock()
        reports = MagicMock()
        proposals = MagicMock()
        audits = MagicMock()
        validations = MagicMock()

        self.db.collection.side_effect = {
            "employees": employees,
            "reports": reports,
        }.__getitem__

        employees.document.return_value = self.employee_ref
        reports.document.return_value = self.report_ref

        self.report_ref.collection.side_effect = {
            "locationProposals": proposals,
            "auditHistory": audits,
        }.__getitem__

        proposals.document.return_value = self.proposal_ref
        audits.document.return_value = self.audit_ref

        self.proposal_ref.collection.return_value = validations
        validations.document.return_value = self.validation_ref

        for reference, data in (
            (self.employee_ref, self.profile),
            (self.report_ref, self.report),
            (self.proposal_ref, self.proposal),
            (self.validation_ref, self.validation),
        ):
            reference.get.return_value.exists = True
            reference.get.return_value.to_dict.return_value = data

        self.audit_ref.get.return_value.exists = False

        self.tx = self.db.transaction.return_value

        decorator = patch(
            MODULE + ".firestore.transactional",
            side_effect=lambda function: function,
        )
        decorator.start()
        self.addCleanup(decorator.stop)

    def apply(self):
        return apply_location_proposal(
            self.db, "e1", RID, PID
        )

    def denied(self, code):
        with self.assertRaises(HTTPException) as result:
            self.apply()

        self.assertEqual(result.exception.status_code, code)
        self.tx.update.assert_not_called()
        self.tx.create.assert_not_called()
        self.tx.set.assert_not_called()
        self.tx.delete.assert_not_called()

    def test_successful_application(self):
        result = self.apply()

        self.assertTrue(result["success"])
        self.assertTrue(result["applied"])
        self.assertEqual(result["officialLatitude"], 31.96)
        self.assertEqual(result["officialLongitude"], 35.92)

    def test_atomic_write_contract(self):
        self.apply()

        self.assertEqual(self.tx.update.call_count, 3)
        self.tx.create.assert_called_once()

        refs = [
            call.args[0]
            for call in self.tx.update.call_args_list
        ]

        self.assertIn(self.report_ref, refs)
        self.assertIn(self.proposal_ref, refs)
        self.assertIn(self.validation_ref, refs)

        self.assertIs(
            self.tx.create.call_args.args[0],
            self.audit_ref,
        )

    def test_original_fields_preserved(self):
        self.apply()

        changes = self.tx.update.call_args_list[0].args[1]

        self.assertEqual(set(changes), {
            "officialLatitude",
            "officialLongitude",
            "officialAreaId",
            "officialAreaName",
            "lastAuditId",
        })

    def test_unknown_area_not_inherited(self):
        result = self.apply()

        self.assertIsNone(result["officialAreaId"])
        self.assertIsNone(result["officialAreaName"])

    def test_verified_area(self):
        self.assignment["areaId"] = "verified_area"
        self.assignment["areaName"] = "Verified Area"

        result = self.apply()

        self.assertEqual(
            result["officialAreaId"], "verified_area"
        )

    def test_incomplete_area_cleared(self):
        self.assignment["areaId"] = "incomplete"

        result = self.apply()

        self.assertIsNone(result["officialAreaId"])
        self.assertIsNone(result["officialAreaName"])

    def test_audit_contract(self):
        self.apply()

        audit = self.tx.create.call_args.args[1]

        self.assertEqual(audit["action"], "location_corrected")
        self.assertEqual(audit["actorUid"], "e1")
        self.assertEqual(audit["reportId"], RID)
        self.assertEqual(audit["proposalId"], PID)
        self.assertEqual(audit["cityId"], "amman")
        self.assertEqual(audit["reason"], self.proposal["reason"])
        self.assertEqual(
            audit["newValues"]["officialLatitude"], 31.96
        )

    def test_proposal_marked_applied(self):
        self.apply()

        changes = self.tx.update.call_args_list[1].args[1]
        self.assertEqual(changes["status"], "applied")
        self.assertEqual(changes["appliedBy"], "e1")

        changes = self.tx.update.call_args_list[2].args[1]
        self.assertTrue(changes["applied"])

    def test_missing_validation(self):
        self.validation_ref.get.return_value.exists = False
        self.denied(409)

    def test_missing_proposal(self):
        self.proposal_ref.get.return_value.exists = False
        self.denied(404)

    def test_cross_city_employee(self):
        self.profile["cityId"] = "irbid"
        self.denied(403)

    def test_inactive_employee(self):
        self.profile["accountStatus"] = "inactive"
        self.denied(403)

    def test_suspended_employee(self):
        self.profile["accountStatus"] = "suspended"
        self.denied(403)

    def test_citizen_denied(self):
        self.profile["role"] = "citizen"
        self.denied(403)

    def test_cross_city_assignment(self):
        self.assignment["cityId"] = "irbid"
        self.denied(403)

    def test_transfer_review_denied(self):
        self.validation["outcome"] = "requires_transfer_review"
        self.denied(409)

    def test_geographic_review_denied(self):
        self.validation["outcome"] = "requires_geographic_review"
        self.denied(409)

    def test_duplicate_application(self):
        self.validation["applied"] = True
        self.denied(409)

    def test_existing_audit(self):
        self.audit_ref.get.return_value.exists = True
        self.denied(409)

    def test_previous_official_correction(self):
        self.report["officialLatitude"] = 31.97
        self.report["officialLongitude"] = 35.93
        self.denied(409)

    def test_unapproved_report(self):
        self.report["reviewStatus"] = "awaiting_review"
        self.denied(409)

    def test_stale_original_coordinates(self):
        self.report["latitude"] = 31.90
        self.denied(409)

    def test_changed_proposed_coordinates(self):
        self.proposal["proposedLatitude"] = 31.99
        self.denied(409)

    def test_changed_original_area(self):
        self.report["areaId"] = "another_area"
        self.denied(409)

    def test_mismatched_validation_report(self):
        self.validation["reportId"] = "another_report"
        self.denied(409)

    def test_mismatched_validation_proposal(self):
        self.validation["proposalId"] = "B" * 20
        self.denied(409)

    def test_nonpending_proposal(self):
        self.proposal["status"] = "applied"
        self.denied(409)

    def test_invalid_proposal_id(self):
        with self.assertRaises(HTTPException) as result:
            apply_location_proposal(
                self.db, "e1", RID, "invalid"
            )

        self.assertEqual(result.exception.status_code, 400)
        self.tx.update.assert_not_called()


class LocationApplicationApiTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)
        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.url = (
            f"/reports/{RID}/location-proposals/{PID}/apply"
        )

        self.headers = {
            "Authorization": "Bearer test-token"
        }

    def test_missing_token(self):
        response = self.client.post(self.url)
        self.assertIn(response.status_code, (401, 403))

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".firestore.client")
    @patch(ROUTES + ".apply_location_proposal")
    def test_endpoint(self, service, database, token):
        service.return_value = {
            "success": True,
            "reportId": RID,
            "proposalId": PID,
            "applied": True,
        }

        response = self.client.post(
            self.url, headers=self.headers
        )

        self.assertEqual(response.status_code, 200)
        self.assertTrue(response.json()["applied"])

        args = service.call_args.kwargs
        self.assertEqual(args["uid"], "e1")
        self.assertEqual(args["report_id"], RID)
        self.assertEqual(args["proposal_id"], PID)

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".apply_location_proposal")
    def test_forged_body_denied(self, service, token):
        response = self.client.post(
            self.url,
            headers=self.headers,
            json={
                "officialLatitude": 31.9,
                "cityId": "irbid",
                "actorUid": "another",
            },
        )

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".apply_location_proposal")
    def test_query_parameters_denied(self, service, token):
        response = self.client.post(
            self.url,
            headers=self.headers,
            params={"cityId": "irbid"},
        )

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()


if __name__ == "__main__":
    unittest.main()

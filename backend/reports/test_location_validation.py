import unittest

from datetime import datetime, timezone
from unittest.mock import MagicMock, patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from firebase_admin import firestore

from backend.geography.service import (
    GeographicAssignment,
    GeographicAssignmentError,
    GeographicConfigurationError,
    UnsupportedLocationError,
    AmbiguousLocationError,
    InvalidCoordinatesError,
)

from backend.reports.location_validation import (
    SAME_CITY,
    TRANSFER_REVIEW,
    LOCATION_REVIEW,
    build_validation,
    resolve_assignment,
    validate_coordinates,
    validate_proposal_id,
    validate_stored_proposal,
    validate_location_proposal,
)

from backend.reports.location_validation_routes import router


MODULE = "backend.reports.location_validation"
ROUTES = "backend.reports.location_validation_routes"
AUTH = "backend.reports.employee_edit_routes"

RID = "report1"
PID = "A" * 20


class GeographicValidationTests(unittest.TestCase):

    def setUp(self):
        self.report = {
            "citizenId": "c1",
            "cityId": "amman",
            "cityName": "Amman",
            "areaId": None,
            "areaName": None,
            "latitude": 31.9539,
            "longitude": 35.9106,
            "reviewStatus": "approved",
            "status": "pending",
        }

        self.proposal = {
            "reportId": RID,
            "actorUid": "e1",
            "cityId": "amman",
            "originalLatitude": 31.9539,
            "originalLongitude": 35.9106,
            "proposedLatitude": 31.9600,
            "proposedLongitude": 35.9200,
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

    def denied(self, code, function, *args):
        with self.assertRaises(HTTPException) as result:
            function(*args)

        self.assertEqual(result.exception.status_code, code)

    def validate(self):
        return validate_stored_proposal(
            RID,
            self.report,
            self.proposal,
        )

    def build(self, assignment, issue=None):
        return build_validation(
            RID,
            PID,
            "e2",
            self.report,
            self.proposal,
            assignment,
            issue,
        )

    def test_valid_coordinates(self):
        self.assertEqual(
            validate_coordinates(31.9539, 35.9106),
            (31.9539, 35.9106),
        )

    def test_coordinate_boundaries(self):
        validate_coordinates(90, 180)
        validate_coordinates(-90, -180)

    def test_invalid_coordinates(self):
        for latitude, longitude in (
            (91, 35),
            (-91, 35),
            (31, 181),
            (31, -181),
            (float("nan"), 35),
            (31, float("inf")),
            (None, 35),
            ("31", 35),
            (True, 35),
            (31, False),
        ):
            with self.subTest(
                latitude=latitude,
                longitude=longitude,
            ):
                self.denied(
                    409,
                    validate_coordinates,
                    latitude,
                    longitude,
                )

    def test_invalid_proposal_id(self):
        for value in (
            "../test",
            "",
            "short",
            "a" * 21,
            None,
        ):
            with self.subTest(value=value):
                self.denied(
                    400,
                    validate_proposal_id,
                    value,
                )

    def test_valid_proposal(self):
        self.assertEqual(
            self.validate(),
            (31.9600, 35.9200),
        )

    def test_missing_proposal(self):
        self.proposal = None
        self.denied(404, self.validate)

    def test_report_mismatch(self):
        self.proposal["reportId"] = "another"
        self.denied(409, self.validate)

    def test_city_mismatch(self):
        self.proposal["cityId"] = "irbid"
        self.denied(409, self.validate)

    def test_missing_author(self):
        self.proposal.pop("actorUid")
        self.denied(409, self.validate)

    def test_invalid_reason(self):
        self.proposal["reason"] = "   "
        self.denied(409, self.validate)

    def test_oversized_reason(self):
        self.proposal["reason"] = "x" * 501
        self.denied(409, self.validate)

    def test_missing_creation_timestamp(self):
        self.proposal.pop("createdAt")
        self.denied(409, self.validate)

    def test_unapproved_report(self):
        self.report["reviewStatus"] = "pending"
        self.denied(409, self.validate)

    def test_rejected_report(self):
        self.report["reviewStatus"] = "rejected"
        self.denied(409, self.validate)

    def test_nonpending_proposal(self):
        self.proposal["status"] = "accepted"
        self.denied(409, self.validate)

    def test_stale_coordinates(self):
        self.report["latitude"] = 31.9000
        self.denied(409, self.validate)

    def test_unchanged_coordinates(self):
        self.proposal["proposedLatitude"] = 31.9539
        self.proposal["proposedLongitude"] = 35.9106
        self.denied(409, self.validate)

    def test_same_city(self):
        event = self.build(self.assignment)

        self.assertEqual(event["outcome"], SAME_CITY)
        self.assertFalse(event["applied"])

    def test_cross_city(self):
        self.assignment["cityId"] = "irbid"
        self.assignment["cityName"] = "Irbid"

        event = self.build(self.assignment)

        self.assertEqual(event["outcome"], TRANSFER_REVIEW)
        self.assertFalse(event["applied"])

        self.assertEqual(
            event["originalLocation"]["cityId"],
            "amman",
        )

    def test_unsupported_location(self):
        event = self.build(None, "unsupported_location")

        self.assertEqual(event["outcome"], LOCATION_REVIEW)
        self.assertIsNone(event["resolvedAssignment"])
        self.assertFalse(event["applied"])

    def test_ambiguous_location(self):
        event = self.build(None, "ambiguous_location")

        self.assertEqual(event["outcome"], LOCATION_REVIEW)
        self.assertFalse(event["applied"])

    def test_original_gps_preserved(self):
        original = self.report.copy()
        proposal = self.proposal.copy()

        event = self.build(self.assignment)

        self.assertEqual(original, self.report)
        self.assertEqual(proposal, self.proposal)

        self.assertEqual(
            event["originalLocation"]["latitude"],
            31.9539,
        )

        self.assertEqual(
            event["proposedLocation"]["latitude"],
            31.9600,
        )

    def test_audit_metadata(self):
        event = self.build(self.assignment)

        self.assertEqual(event["actorUid"], "e2")
        self.assertEqual(event["proposalActorUid"], "e1")
        self.assertEqual(event["reportId"], RID)
        self.assertEqual(event["proposalId"], PID)

        self.assertIs(
            event["createdAt"],
            firestore.SERVER_TIMESTAMP,
        )

    @patch(MODULE + ".get_geographic_service")
    def test_known_city_unknown_area(self, service):
        service.return_value.resolve.return_value = (
            GeographicAssignment(
                city_id="amman",
                city_name="Amman",
                area_id=None,
                area_name=None,
            )
        )

        assignment, issue = resolve_assignment(31.96, 35.92)

        self.assertIsNone(issue)
        self.assertEqual(assignment["cityId"], "amman")
        self.assertIsNone(assignment["areaId"])
        self.assertIsNone(assignment["areaName"])

    @patch(MODULE + ".get_geographic_service")
    def test_complete_area_assignment(self, service):
        service.return_value.resolve.return_value = (
            GeographicAssignment(
                city_id="amman",
                city_name="Amman",
                area_id="test_area",
                area_name="Synthetic Test Area",
            )
        )

        assignment, issue = resolve_assignment(31.96, 35.92)

        self.assertIsNone(issue)
        self.assertEqual(assignment["areaId"], "test_area")

    @patch(MODULE + ".get_geographic_service")
    def test_incomplete_area_cleared(self, service):
        service.return_value.resolve.return_value = (
            GeographicAssignment(
                city_id="amman",
                city_name="Amman",
                area_id="test_area",
                area_name=None,
            )
        )

        assignment, _ = resolve_assignment(31.96, 35.92)

        self.assertIsNone(assignment["areaId"])
        self.assertIsNone(assignment["areaName"])

    @patch(MODULE + ".get_geographic_service")
    def test_unsupported_resolver_result(self, service):
        service.return_value.resolve.side_effect = (
            UnsupportedLocationError("Unsupported")
        )

        result, issue = resolve_assignment(31.96, 35.92)

        self.assertIsNone(result)
        self.assertEqual(issue, "unsupported_location")

    @patch(MODULE + ".get_geographic_service")
    def test_ambiguous_resolver_result(self, service):
        service.return_value.resolve.side_effect = (
            AmbiguousLocationError("Ambiguous")
        )

        result, issue = resolve_assignment(31.96, 35.92)

        self.assertIsNone(result)
        self.assertEqual(issue, "ambiguous_location")

    @patch(MODULE + ".get_geographic_service")
    def test_service_outage(self, service):
        service.return_value.resolve.side_effect = (
            GeographicAssignmentError("Unavailable")
        )

        self.denied(
            503,
            resolve_assignment,
            31.96,
            35.92,
        )

    @patch(MODULE + ".get_geographic_service")
    def test_configuration_error(self, service):
        service.side_effect = GeographicConfigurationError(
            "Unavailable"
        )

        self.denied(
            503,
            resolve_assignment,
            31.96,
            35.92,
        )

    @patch(MODULE + ".get_geographic_service")
    def test_invalid_resolver_coordinates(self, service):
        service.return_value.resolve.side_effect = (
            InvalidCoordinatesError("Invalid")
        )

        self.denied(
            409,
            resolve_assignment,
            31.96,
            35.92,
        )

    def database(self, city="amman", status="active"):
        db = MagicMock()
        employees = MagicMock()
        reports = MagicMock()

        db.collection.side_effect = {
            "employees": employees,
            "reports": reports,
        }.__getitem__

        employee = employees.document.return_value.get.return_value

        employee.exists = True
        employee.to_dict.return_value = {
            "role": "employee",
            "cityId": city,
            "accountStatus": status,
        }

        report = reports.document.return_value

        report.get.return_value.exists = True
        report.get.return_value.to_dict.return_value = self.report

        proposal = report.collection.return_value.document.return_value

        proposal.get.return_value.exists = True
        proposal.get.return_value.to_dict.return_value = self.proposal

        validation = (
            proposal.collection.return_value.document.return_value
        )

        validation.get.return_value.exists = False

        return db, report, proposal, validation

    @patch(MODULE + ".resolve_assignment")
    def test_cross_city_employee(self, resolver):
        db, _, _, _ = self.database(city="irbid")

        self.denied(
            403,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        resolver.assert_not_called()

    @patch(MODULE + ".resolve_assignment")
    def test_inactive_employee(self, resolver):
        db, _, _, _ = self.database(status="inactive")

        self.denied(
            403,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        resolver.assert_not_called()

    @patch(MODULE + ".resolve_assignment")
    def test_suspended_employee(self, resolver):
        db, _, _, _ = self.database(status="suspended")

        self.denied(
            403,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        resolver.assert_not_called()

    @patch(MODULE + ".resolve_assignment")
    def test_duplicate_validation(self, resolver):
        db, _, _, validation = self.database()

        validation.get.return_value.exists = True

        self.denied(
            409,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        resolver.assert_not_called()

    @patch(MODULE + ".resolve_assignment")
    def test_missing_stored_proposal(self, resolver):
        db, _, proposal, _ = self.database()

        proposal.get.return_value.exists = False

        self.denied(
            404,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        resolver.assert_not_called()

    @patch(MODULE + ".firestore.transactional", side_effect=lambda f: f)
    @patch(MODULE + ".resolve_assignment")
    def test_validation_and_proposal_outcome_atomic(self, resolver, decorator):
        db, report, proposal, validation = self.database()

        resolver.return_value = (self.assignment, None)

        result = validate_location_proposal(
            db, "e1", RID, PID
        )

        tx = db.transaction.return_value

        tx.create.assert_called_once()
        tx.update.assert_called_once_with(
            validation.parent.parent,
            {
                "validationOutcome": SAME_CITY,
                "validatedAt": firestore.SERVER_TIMESTAMP,
            },
        )
        tx.set.assert_not_called()
        tx.delete.assert_not_called()

        self.assertIs(tx.create.call_args.args[0], validation)

        self.assertEqual(result["outcome"], SAME_CITY)
        self.assertFalse(result["applied"])

        self.assertEqual(report.get.call_count, 2)
        self.assertEqual(proposal.get.call_count, 2)

        resolver.assert_called_once_with(31.96, 35.92)

    @patch(MODULE + ".firestore.transactional", side_effect=lambda f: f)
    @patch(MODULE + ".resolve_assignment")
    def test_concurrent_proposal_change(self, resolver, decorator):
        db, _, proposal, _ = self.database()

        changed = {
            **self.proposal,
            "proposedLatitude": 31.9900,
        }

        proposal.get.return_value.to_dict.side_effect = [
            self.proposal,
            changed,
        ]

        resolver.return_value = (self.assignment, None)

        self.denied(
            409,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        db.transaction.return_value.create.assert_not_called()

    @patch(MODULE + ".firestore.transactional", side_effect=lambda f: f)
    @patch(MODULE + ".resolve_assignment")
    def test_concurrent_report_change(self, resolver, decorator):
        db, report, _, _ = self.database()

        changed = {
            **self.report,
            "citizenId": "different",
        }

        report.get.return_value.to_dict.side_effect = [
            self.report,
            changed,
        ]

        resolver.return_value = (self.assignment, None)

        self.denied(
            409,
            validate_location_proposal,
            db, "e1", RID, PID,
        )

        db.transaction.return_value.create.assert_not_called()


class GeographicValidationApiTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)

        self.client = TestClient(app)
        self.addCleanup(self.client.close)

        self.url = (
            f"/reports/{RID}/location-proposals/{PID}/validate"
        )

        self.headers = {
            "Authorization": "Bearer test-token"
        }

    def test_missing_token(self):
        response = self.client.post(self.url)

        self.assertIn(response.status_code, (401, 403))

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".firestore.client")
    @patch(ROUTES + ".validate_location_proposal")
    def test_endpoint(self, service, database, token):
        service.return_value = {
            "success": True,
            "outcome": SAME_CITY,
            "applied": False,
        }

        response = self.client.post(
            self.url,
            headers=self.headers,
        )

        self.assertEqual(response.status_code, 200)

        args = service.call_args.kwargs

        self.assertEqual(args["uid"], "e1")
        self.assertEqual(args["report_id"], RID)
        self.assertEqual(args["proposal_id"], PID)

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".validate_location_proposal")
    def test_client_supplied_coordinates_denied(self, service, token):
        response = self.client.post(
            self.url,
            headers=self.headers,
            json={
                "latitude": 31.9,
                "longitude": 35.9,
                "cityId": "amman",
            },
        )

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".validate_location_proposal")
    def test_forged_employee_denied(self, service, token):
        response = self.client.post(
            self.url,
            headers=self.headers,
            json={"employeeId": "other"},
        )

        self.assertEqual(response.status_code, 422)
        service.assert_not_called()

    @patch(AUTH + ".verify_employee_token", return_value="e1")
    @patch(ROUTES + ".validate_location_proposal")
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

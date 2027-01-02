import io
import os
import re
import json
import uuid
import secrets
import logging
import threading
import unittest

from datetime import datetime
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from urllib.error import URLError
from urllib.parse import urlparse, parse_qs

import requests
import firebase_admin

from firebase_admin import auth, firestore, credentials
from google.auth.credentials import AnonymousCredentials
from google.api_core.exceptions import AlreadyExists

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.reports.location_validation_routes import router

from backend.reports.location_validation import (
    SAME_CITY,
    TRANSFER_REVIEW,
    LOCATION_REVIEW,
    get_geographic_service,
)


PROJECT = "demo-rasd"

logging.disable(logging.CRITICAL)


def emulator_host(variable):
    value = os.environ.get(variable, "")

    match = re.fullmatch(
        r"127\.0\.0\.1:(\d{1,5})",
        value,
    )

    if not match or not 1 <= int(match.group(1)) <= 65535:
        raise RuntimeError(
            f"Emulator isolation failed: {variable}"
        )

    return value


class EmulatorCredentials(credentials.Base):
    def get_credential(self):
        return AnonymousCredentials()


class GeographicIntegration(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.auth_host = emulator_host(
            "FIREBASE_AUTH_EMULATOR_HOST"
        )

        cls.firestore_host = emulator_host(
            "FIRESTORE_EMULATOR_HOST"
        )

        if os.environ.get("GCLOUD_PROJECT", PROJECT) != PROJECT:
            raise RuntimeError("Unexpected Firebase project")

        os.environ["GCLOUD_PROJECT"] = PROJECT
        os.environ["GOOGLE_CLOUD_PROJECT"] = PROJECT

        cls.firebase_app = firebase_admin.initialize_app(
            EmulatorCredentials(),
            {"projectId": PROJECT},
        )

        cls.addClassCleanup(
            firebase_admin.delete_app,
            cls.firebase_app,
        )

        cls.db = firestore.client(app=cls.firebase_app)

        if cls.db.project != PROJECT:
            raise RuntimeError("Incorrect Firestore project")

        cls.app = FastAPI()
        cls.app.include_router(router)

        cls.client = TestClient(cls.app)
        cls.addClassCleanup(cls.client.close)

        cls.users = {}
        cls.profiles = []
        cls.reports = []

        cls.run_id = uuid.uuid4().hex[:12]

        cls.addClassCleanup(cls.cleanup_records)

        print("\n===== W4 GEOGRAPHIC INTEGRATION =====")
        print("Firebase project:", PROJECT)
        print("Auth Emulator:", cls.auth_host)
        print("Firestore Emulator:", cls.firestore_host)
        print("LocationIQ responses: SIMULATED")
        print("Production Firebase: DISABLED")
        print("External geographic requests: DISABLED\n")

        cls.create_account("employee1")
        cls.create_account("employee2")
        cls.create_account("foreign", city="irbid")
        cls.create_account("inactive", status="inactive")
        cls.create_account("suspended", status="suspended")
        cls.create_account("citizen", role="citizen")

        print("PASS | Six isolated accounts created")

    @classmethod
    def create_account(
        cls,
        label,
        city="amman",
        status="active",
        role="employee",
    ):
        response = requests.post(
            f"http://{cls.auth_host}"
            "/identitytoolkit.googleapis.com/v1/accounts:signUp",
            params={"key": "demo-key"},
            json={
                "email": f"{label}-{cls.run_id}@example.com",
                "password": secrets.token_urlsafe(24),
                "returnSecureToken": True,
            },
            timeout=20,
        )

        if response.status_code != 200:
            raise RuntimeError(
                f"Emulator signup HTTP {response.status_code}"
            )

        result = response.json()
        uid = result["localId"]

        collection = (
            "employees"
            if role == "employee"
            else "citizens"
        )

        ref = cls.db.collection(collection).document(uid)

        cls.users[label] = {
            "uid": uid,
            "headers": {
                "Authorization": "Bearer " + result["idToken"]
            },
            "ref": ref,
        }

        cls.profiles.append(ref)

        profile = {
            "role": role,
            "accountStatus": status,
        }

        if role == "employee":
            profile["cityId"] = city

        ref.create(profile)

    @classmethod
    def cleanup_records(cls):
        print("\n===== GEOGRAPHIC TEST CLEANUP =====")

        errors = []

        for report in cls.reports:
            try:
                for proposal in report.collection(
                    "locationProposals"
                ).stream():

                    validation_collection = (
                        proposal.reference.collection("validation")
                    )

                    for result in validation_collection.stream():
                        result.reference.delete()

                    if list(validation_collection.stream()):
                        errors.append("Validation still exists")

                    proposal.reference.delete()

                report.delete()

                if report.get().exists:
                    errors.append("Report still exists")

                if list(report.collection("locationProposals").stream()):
                    errors.append("Proposal still exists")

            except Exception as exc:
                errors.append(type(exc).__name__)

        for profile in cls.profiles:
            try:
                profile.delete()

                if profile.get().exists:
                    errors.append("Profile still exists")

            except Exception as exc:
                errors.append(type(exc).__name__)

        for user in cls.users.values():
            try:
                auth.delete_user(user["uid"])
            except Exception as exc:
                errors.append(type(exc).__name__)

        try:
            remaining = {
                user.uid for user in auth.list_users().iterate_all()
            }

            created = {
                user["uid"] for user in cls.users.values()
            }

            if created.intersection(remaining):
                errors.append("Auth account still exists")

        except Exception as exc:
            errors.append(type(exc).__name__)

        if errors:
            raise AssertionError(
                "Cleanup failed: " + ", ".join(errors)
            )

        print("PASS | Validation records removed")
        print("PASS | Location proposals removed")
        print("PASS | Temporary complaints removed")
        print("PASS | Temporary account profiles removed")
        print("PASS | Temporary Firebase Auth accounts removed")

    def setUp(self):
        self.environment = patch.dict(
            os.environ,
            {
                "LOCATIONIQ_API_KEY": "synthetic-emulator-key",
                "RASD_GEOJSON_PATH": "untrusted-test-fixture.geojson",
            },
        )

        self.environment.start()
        self.addCleanup(self.environment.stop)

        self.lookup_patch = patch(
            "backend.geography.service.urlopen",
            side_effect=self.simulated_lookup,
        )

        self.lookup = self.lookup_patch.start()
        self.addCleanup(self.lookup_patch.stop)

        self.address = {
            "country_code": "jo",
            "city": "Amman",
            "suburb": "Unverified Neighborhood",
        }

        self.report = self.db.collection("reports").document()
        self.reports.append(self.report)

        self.proposal = self.report.collection(
            "locationProposals"
        ).document()

        self.validation = self.proposal.collection(
            "validation"
        ).document("geographic")

        self.report.create({
            "citizenId": self.users["citizen"]["uid"],
            "cityId": "amman",
            "cityName": "Amman",
            "areaId": None,
            "areaName": None,
            "latitude": 31.9539,
            "longitude": 35.9106,
            "reviewStatus": "approved",
            "status": "pending",
            "category": "garbage",
            "officialCategory": "pothole",
            "priority": "high",
            "description": "Temporary geographic validation test",
            "createdAt": firestore.SERVER_TIMESTAMP,
        })

        self.proposal.create({
            "reportId": self.report.id,
            "actorUid": self.users["employee1"]["uid"],
            "cityId": "amman",
            "originalLatitude": 31.9539,
            "originalLongitude": 35.9106,
            "proposedLatitude": 31.9600,
            "proposedLongitude": 35.9200,
            "reason": "Incorrect complaint location",
            "status": "pending_geographic_validation",
            "createdAt": firestore.SERVER_TIMESTAMP,
        })

        self.url = (
            f"/reports/{self.report.id}"
            f"/location-proposals/{self.proposal.id}/validate"
        )

    def simulated_lookup(self, url, timeout=None):
        parsed = urlparse(url)

        self.assertEqual(parsed.scheme, "https")
        self.assertEqual(parsed.hostname, "us1.locationiq.com")

        query = parse_qs(parsed.query)

        self.assertEqual(float(query["lat"][0]), 31.9600)
        self.assertEqual(float(query["lon"][0]), 35.9200)

        payload = {"address": self.address}

        return io.BytesIO(
            json.dumps(payload).encode("utf-8")
        )

    def validate(self, label="employee1"):
        return self.client.post(
            self.url,
            headers=self.users[label]["headers"],
        )

    def state(self):
        return (
            self.report.get().to_dict(),
            self.proposal.get().to_dict(),
            self.validation.get().to_dict(),
        )

    def denied(self, expected, label="employee1"):
        before = self.state()

        response = self.validate(label)

        self.assertEqual(
            response.status_code,
            expected,
        )

        self.assertEqual(self.state(), before)

    def verify_result(self, outcome, label="employee1"):
        before = self.state()

        response = self.validate(label)

        self.assertEqual(response.status_code, 200)

        body = response.json()

        self.assertTrue(body["success"])
        self.assertEqual(body["outcome"], outcome)
        self.assertFalse(body["applied"])

        report, proposal, event = self.state()

        self.assertEqual(report, before[0])
        self.assertEqual(proposal, before[1])

        self.assertIsNotNone(event)

        self.assertEqual(event["reportId"], self.report.id)
        self.assertEqual(event["proposalId"], self.proposal.id)
        self.assertEqual(event["outcome"], outcome)

        self.assertEqual(
            event["actorUid"],
            self.users[label]["uid"],
        )

        self.assertEqual(
            event["proposalActorUid"],
            self.users["employee1"]["uid"],
        )

        self.assertEqual(
            event["action"],
            "location_proposal_validated",
        )

        self.assertFalse(event["applied"])
        self.assertIsInstance(event["createdAt"], datetime)

        self.assertEqual(
            event["originalLocation"]["latitude"],
            31.9539,
        )

        self.assertEqual(
            event["originalLocation"]["longitude"],
            35.9106,
        )

        self.assertEqual(
            event["proposedLocation"]["latitude"],
            31.9600,
        )

        self.assertEqual(
            event["proposedLocation"]["longitude"],
            35.9200,
        )

        self.assertEqual(
            event["resolvedAssignment"],
            body["resolvedAssignment"],
        )

        self.assertEqual(
            len(list(self.proposal.collection("validation").stream())),
            1,
        )

        return event

    def test_01_same_city_validation(self):
        result = self.verify_result(SAME_CITY)

        self.assertEqual(
            result["resolvedAssignment"]["cityId"],
            "amman",
        )

        self.assertIsNone(result["issue"])

        self.lookup.assert_called_once()

    def test_02_uses_bundled_area_instead_of_unverified_suburb(self):
        result = self.verify_result(SAME_CITY)

        assignment = result["resolvedAssignment"]

        self.assertEqual(assignment["areaId"], "JO11011")
        self.assertEqual(assignment["areaName"], "قصبة عمان")

    def test_03_cross_city_requires_transfer_review(self):
        self.address["city"] = "Irbid"

        result = self.verify_result(TRANSFER_REVIEW)

        self.assertEqual(
            result["resolvedAssignment"]["cityId"],
            "irbid",
        )

        self.assertEqual(
            self.report.get().to_dict()["cityId"],
            "amman",
        )

    def test_04_foreign_country(self):
        self.address = {
            "country_code": "de",
            "city": "Bonn",
        }

        result = self.verify_result(LOCATION_REVIEW)

        self.assertEqual(
            result["issue"],
            "unsupported_location",
        )

        self.assertIsNone(result["resolvedAssignment"])

    def test_05_unsupported_city(self):
        self.address["city"] = "Unsupported Test City"

        result = self.verify_result(LOCATION_REVIEW)

        self.assertIsNone(result["resolvedAssignment"])

    def test_06_missing_city_no_governorate_guess(self):
        self.address = {
            "country_code": "jo",
            "state": "Amman",
            "county": "Amman",
        }

        result = self.verify_result(LOCATION_REVIEW)

        self.assertIsNone(result["resolvedAssignment"])

    def test_07_town_alias(self):
        self.address = {
            "country_code": "jo",
            "town": "Amman",
        }

        self.verify_result(SAME_CITY)

    def test_08_other_same_city_employee(self):
        event = self.verify_result(SAME_CITY, "employee2")

        self.assertNotEqual(
            event["actorUid"],
            event["proposalActorUid"],
        )

    def test_09_cross_city_employee(self):
        self.denied(403, "foreign")
        self.lookup.assert_not_called()

    def test_10_inactive_employee(self):
        self.denied(403, "inactive")
        self.lookup.assert_not_called()

    def test_11_suspended_employee(self):
        self.denied(403, "suspended")
        self.lookup.assert_not_called()

    def test_12_citizen_denied(self):
        self.denied(403, "citizen")
        self.lookup.assert_not_called()

    def test_13_missing_authentication(self):
        original = self.state()

        response = self.client.post(self.url)

        self.assertIn(response.status_code, (401, 403))
        self.assertEqual(self.state(), original)
        self.lookup.assert_not_called()

    def test_14_missing_proposal(self):
        self.proposal.delete()

        self.denied(404)
        self.lookup.assert_not_called()

    def test_15_mismatched_report(self):
        self.proposal.update({"reportId": "another"})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_16_mismatched_city(self):
        self.proposal.update({"cityId": "irbid"})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_17_stale_original_coordinates(self):
        self.report.update({"latitude": 31.8000})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_18_unapproved_report(self):
        self.report.update({"reviewStatus": "pending"})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_19_rejected_report(self):
        self.report.update({"reviewStatus": "rejected"})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_20_unassigned_report(self):
        self.report.update({"cityId": None})

        self.denied(403)
        self.lookup.assert_not_called()

    def test_21_invalid_coordinates(self):
        self.proposal.update({"proposedLatitude": 95.0})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_22_unchanged_coordinates(self):
        self.proposal.update({
            "proposedLatitude": 31.9539,
            "proposedLongitude": 35.9106,
        })

        self.denied(409)
        self.lookup.assert_not_called()

    def test_23_nonpending_proposal(self):
        self.proposal.update({"status": "accepted"})

        self.denied(409)
        self.lookup.assert_not_called()

    def test_24_client_supplied_coordinates(self):
        before = self.state()

        response = self.client.post(
            self.url,
            headers=self.users["employee1"]["headers"],
            json={
                "latitude": 32.5556,
                "longitude": 35.8500,
                "cityId": "irbid",
            },
        )

        self.assertEqual(response.status_code, 422)
        self.assertEqual(before, self.state())
        self.lookup.assert_not_called()

    def test_25_client_query_parameters(self):
        before = self.state()

        response = self.client.post(
            self.url,
            headers=self.users["employee1"]["headers"],
            params={"cityId": "irbid"},
        )

        self.assertEqual(response.status_code, 422)
        self.assertEqual(before, self.state())
        self.lookup.assert_not_called()

    def test_26_lookup_outage_retry(self):
        self.lookup.side_effect = URLError("Simulated outage")

        self.denied(503)

        self.assertFalse(self.validation.get().exists)

        self.lookup.side_effect = self.simulated_lookup

        self.verify_result(SAME_CITY)

    def test_27_missing_api_configuration(self):
        with patch.dict(
            os.environ,
            {"LOCATIONIQ_API_KEY": ""},
        ):
            self.denied(503)

        self.lookup.assert_not_called()

    def test_28_geojson_fallback_disabled(self):
        with patch(
            "backend.geography.service.GeographicAssignmentService"
        ) as polygons:

            service = get_geographic_service()

            self.assertIsNone(service._polygons)

            polygons.assert_not_called()

        self.lookup.side_effect = URLError("Simulated outage")

        self.denied(503)

    def test_29_duplicate_validation(self):
        self.verify_result(SAME_CITY)

        self.lookup.reset_mock()

        self.denied(409, "employee2")

        self.lookup.assert_not_called()

    def test_30_employee_suspended_during_lookup(self):
        employee = self.users["employee1"]["ref"]

        def change_account(url, timeout=None):
            employee.update({"accountStatus": "suspended"})

            return self.simulated_lookup(url, timeout)

        self.lookup.side_effect = change_account

        try:
            response = self.validate()

            self.assertEqual(response.status_code, 403)
            self.assertFalse(self.validation.get().exists)

        finally:
            employee.update({"accountStatus": "active"})

    def test_31_employee_city_changed_during_lookup(self):
        employee = self.users["employee1"]["ref"]

        def change_city(url, timeout=None):
            employee.update({"cityId": "irbid"})

            return self.simulated_lookup(url, timeout)

        self.lookup.side_effect = change_city

        try:
            response = self.validate()

            self.assertEqual(response.status_code, 403)
            self.assertFalse(self.validation.get().exists)

        finally:
            employee.update({"cityId": "amman"})

    def test_32_proposal_changed_during_lookup(self):
        def change_proposal(url, timeout=None):
            self.proposal.update({
                "proposedLatitude": 31.9700,
            })

            return self.simulated_lookup(url, timeout)

        self.lookup.side_effect = change_proposal

        response = self.validate()

        self.assertEqual(response.status_code, 409)
        self.assertFalse(self.validation.get().exists)

    def test_33_report_changed_during_lookup(self):
        def change_report(url, timeout=None):
            self.report.update({
                "latitude": 31.8000,
            })

            return self.simulated_lookup(url, timeout)

        self.lookup.side_effect = change_report

        response = self.validate()

        self.assertEqual(response.status_code, 409)
        self.assertFalse(self.validation.get().exists)

    def test_34_concurrent_validation(self):
        before = self.state()

        barrier = threading.Barrier(2)

        def simultaneous_lookup(url, timeout=None):
            barrier.wait(timeout=30)

            return self.simulated_lookup(url, timeout)

        self.lookup.side_effect = simultaneous_lookup

        def worker(label):
            with TestClient(self.app) as local_client:
                response = local_client.post(
                    self.url,
                    headers=self.users[label]["headers"],
                )

                return label, response.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [
                pool.submit(worker, label)
                for label in ("employee1", "employee2")
            ]

            results = [
                future.result(timeout=120)
                for future in futures
            ]

        statuses = sorted(code for _, code in results)

        print("\nConcurrent validation results:", statuses)

        self.assertEqual(statuses, [200, 409])

        winner = next(
            label for label, code in results
            if code == 200
        )

        report, proposal, event = self.state()

        self.assertEqual(report, before[0])
        self.assertEqual(proposal, before[1])

        self.assertEqual(
            event["actorUid"],
            self.users[winner]["uid"],
        )

        self.assertEqual(
            len(list(self.proposal.collection("validation").stream())),
            1,
        )

        print("PASS | Exactly one validation committed")
        print("PASS | No duplicate validation records")
        print("PASS | Original complaint preserved")

    def test_35_atomic_rollback(self):
        before = self.state()

        conflict = self.db.collection("reports").document()

        self.reports.append(conflict)

        conflict.create({"marker": "existing"})

        original_conflict = conflict.get().to_dict()

        transaction_type = type(self.db.transaction())

        original_create = transaction_type.create

        def inject_conflict(transaction, reference, data):
            result = original_create(
                transaction,
                reference,
                data,
            )

            if reference.path == self.validation.path:
                original_create(
                    transaction,
                    conflict,
                    {"marker": "forced-conflict"},
                )

            return result

        with patch.object(
            transaction_type,
            "create",
            new=inject_conflict,
        ):
            response = self.validate()

        self.assertEqual(response.status_code, 409)
        self.assertEqual(self.state(), before)

        self.assertEqual(
            conflict.get().to_dict(),
            original_conflict,
        )

        self.assertFalse(self.validation.get().exists)

        print("\nPASS | Geographic transaction rollback confirmed")


if __name__ == "__main__":
    unittest.main(verbosity=2)

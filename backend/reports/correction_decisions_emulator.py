import os
import re
import uuid
import secrets
import logging
import threading
import unittest

from datetime import datetime, timezone, timedelta
from concurrent.futures import ThreadPoolExecutor

import requests
import firebase_admin

from firebase_admin import auth, firestore, credentials
from google.auth.credentials import AnonymousCredentials
from google.api_core.exceptions import AlreadyExists

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.reports.correction_decision_routes import router
from backend.reports.correction_routes import router as correction_router
from backend.reports.correction_decisions import apply_decision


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


class CorrectionDecisionIntegration(unittest.TestCase):

    @classmethod
    def setUpClass(cls):
        cls.auth_host = emulator_host(
            "FIREBASE_AUTH_EMULATOR_HOST"
        )

        cls.firestore_host = emulator_host(
            "FIRESTORE_EMULATOR_HOST"
        )

        if os.environ.get("GCLOUD_PROJECT", PROJECT) != PROJECT:
            raise RuntimeError("Incorrect Firebase project")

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
        cls.app.include_router(correction_router)

        cls.client = TestClient(cls.app)
        cls.addClassCleanup(cls.client.close)

        cls.run_id = uuid.uuid4().hex[:12]

        cls.users = {}
        cls.profiles = []
        cls.reports = []

        cls.addClassCleanup(cls.cleanup_records)

        print("\n===== W4 CORRECTION DECISION INTEGRATION =====")
        print("Project:", PROJECT)
        print("Auth:", cls.auth_host)
        print("Firestore:", cls.firestore_host)
        print("Production Firebase: DISABLED")
        print("Cloudinary uploads: DISABLED\n")

        cls.create_account("employee1")
        cls.create_account("employee2")
        cls.create_account("foreign", city="irbid")
        cls.create_account("inactive", status="inactive")
        cls.create_account("suspended", status="suspended")
        cls.create_account("citizen", role="citizen")
        cls.create_account("other", role="citizen")

        print("PASS | Seven isolated accounts created\n")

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
                f"Account creation HTTP {response.status_code}"
            )

        data = response.json()
        uid = data["localId"]

        cls.users[label] = {
            "uid": uid,
            "headers": {
                "Authorization": "Bearer " + data["idToken"]
            },
        }

        collection = (
            "employees"
            if role == "employee"
            else "citizens"
        )

        ref = cls.db.collection(collection).document(uid)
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
        print("\n===== CLEANUP =====")

        errors = []

        for report in cls.reports:
            try:
                for correction in report.collection(
                    "correctionRequests"
                ).stream():

                    for event in correction.reference.collection(
                        "audit"
                    ).stream():
                        event.reference.delete()

                    correction.reference.delete()

                report.delete()

                if report.get().exists:
                    errors.append("Report still exists")

                if list(
                    report.collection("correctionRequests").stream()
                ):
                    errors.append("Correction still exists")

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

            if remaining.intersection(created):
                errors.append("Auth account still exists")

        except Exception as exc:
            errors.append(type(exc).__name__)

        if errors:
            raise AssertionError(
                "Cleanup errors: " + ", ".join(errors)
            )

        print("PASS | Temporary corrections removed")
        print("PASS | Temporary audit events removed")
        print("PASS | Temporary reports removed")
        print("PASS | Temporary profiles removed")
        print("PASS | Temporary Auth accounts removed")

    def setUp(self):
        self.report = self.db.collection("reports").document()

        self.reports.append(self.report)

        self.request = self.report.collection(
            "correctionRequests"
        ).document()

        self.audit = self.request.collection(
            "audit"
        ).document("decision")

        self.now = datetime.now(timezone.utc)

        self.report.create({
            "citizenId": self.users["citizen"]["uid"],
            "cityId": "amman",
            "cityName": "Amman",
            "areaId": None,
            "areaName": None,
            "reviewStatus": "approved",
            "status": "resolved",
            "category": "garbage",
            "officialCategory": "pothole",
            "priority": "high",
            "description": "W4 correction integration",
            "createdAt": self.now - timedelta(days=3),
            "workStartedAt": self.now - timedelta(days=2),
            "resolvedAt": self.now - timedelta(days=1),
            "citizenConfirmedAt": self.now,
        })

        self.request.create({
            "reportId": self.report.id,
            "citizenId": self.users["citizen"]["uid"],
            "reasonType": "incorrect_status",
            "reason": "The reported problem still exists.",
            "status": "pending",
            "createdAt": firestore.SERVER_TIMESTAMP,
            "hasImage": True,
            "imageFormat": "jpg",
            "imagePublicId": (
                f"rasd/corrections/{self.report.id}/{self.request.id}"
            ),
        })

        self.url = (
            f"/reports/{self.report.id}"
            f"/correction-requests/{self.request.id}"
            "/decision"
        )

    def decide(
        self,
        label="employee1",
        decision="accepted",
        reason=None,
        reopen=False,
        extra=None,
    ):
        payload = {
            "decision": decision,
            "reopenResolved": reopen,
        }

        if reason is not None:
            payload["decisionReason"] = reason

        if extra:
            payload.update(extra)

        return self.client.post(
            self.url,
            headers=self.users[label]["headers"],
            json=payload,
        )

    def state(self):
        return (
            self.report.get().to_dict(),
            self.request.get().to_dict(),
            self.audit.get().to_dict(),
        )

    def unchanged_denial(self, expected, **kwargs):
        before = self.state()

        response = self.decide(**kwargs)

        self.assertEqual(
            response.status_code,
            expected,
        )

        self.assertEqual(self.state(), before)

    def verify_image(self, before, after):
        for key in (
            "hasImage",
            "imageFormat",
            "imagePublicId",
        ):
            self.assertEqual(before[key], after[key])

    def verify_audit(self, before, result, actor, decision):
        old_report, old_request, _ = before
        report, request, event = result

        self.assertIsNotNone(event)

        self.assertEqual(event["reportId"], self.report.id)
        self.assertEqual(event["requestId"], self.request.id)
        self.assertEqual(event["actorUid"], self.users[actor]["uid"])
        self.assertEqual(event["cityId"], "amman")
        self.assertEqual(event["action"], "correction_" + decision)

        self.assertEqual(
            event["oldValues"],
            {
                "requestStatus": old_request["status"],
                "complaintStatus": old_report["status"],
                "resolvedAt": old_report["resolvedAt"],
                "citizenConfirmedAt": old_report["citizenConfirmedAt"],
            },
        )

        self.assertEqual(
            event["newValues"],
            {
                "requestStatus": request["status"],
                "complaintStatus": report["status"],
                "resolvedAt": report["resolvedAt"],
                "citizenConfirmedAt": report["citizenConfirmedAt"],
                "reopened": request["reopened"],
                "decisionReason": request["decisionReason"],
            },
        )

        self.assertIsInstance(event["createdAt"], datetime)

        self.assertEqual(
            request["decidedAt"],
            event["createdAt"],
        )

        self.assertEqual(
            request["decidedBy"],
            self.users[actor]["uid"],
        )

        self.assertEqual(
            len(list(self.request.collection("audit").stream())),
            1,
        )

        self.verify_image(old_request, request)

    def test_01_acceptance(self):
        before = self.state()

        response = self.decide()

        self.assertEqual(response.status_code, 200)

        result = self.state()

        self.assertEqual(result[0], before[0])
        self.assertEqual(result[1]["status"], "accepted")
        self.assertFalse(result[1]["reopened"])

        self.verify_audit(
            before, result, "employee1", "accepted"
        )

    def test_02_rejection(self):
        before = self.state()

        response = self.decide(
            label="employee2",
            decision="rejected",
            reason="  Evidence is insufficient.  ",
        )

        self.assertEqual(response.status_code, 200)

        result = self.state()

        self.assertEqual(result[0], before[0])
        self.assertEqual(result[1]["status"], "rejected")

        self.assertEqual(
            result[1]["decisionReason"],
            "Evidence is insufficient.",
        )

        self.verify_audit(
            before, result, "employee2", "rejected"
        )

    def test_03_reopening(self):
        before = self.state()

        response = self.decide(reopen=True)

        self.assertEqual(response.status_code, 200)

        result = self.state()
        report, request, event = result

        self.assertTrue(request["reopened"])
        self.assertEqual(report["status"], "in_progress")
        self.assertIsNone(report["resolvedAt"])
        self.assertIsNone(report["citizenConfirmedAt"])

        self.assertEqual(
            report["lastCorrectionRequestId"],
            self.request.id,
        )

        expected = {
            **before[0],
            "status": "in_progress",
            "resolvedAt": None,
            "citizenConfirmedAt": None,
            "lastCorrectionRequestId": self.request.id,
        }

        self.assertEqual(report, expected)

        self.verify_audit(
            before, result, "employee1", "accepted"
        )

    def test_04_cross_city(self):
        self.unchanged_denial(403, label="foreign")

    def test_05_inactive_employee(self):
        self.unchanged_denial(403, label="inactive")

    def test_06_suspended_employee(self):
        self.unchanged_denial(403, label="suspended")

    def test_07_citizen_decision(self):
        self.unchanged_denial(403, label="citizen")

    def test_08_missing_token(self):
        before = self.state()

        response = self.client.post(
            self.url,
            json={"decision": "accepted"},
        )

        self.assertIn(response.status_code, (401, 403))
        self.assertEqual(self.state(), before)

    def test_09_missing_rejection_reason(self):
        self.unchanged_denial(400, decision="rejected")

    def test_10_blank_rejection_reason(self):
        self.unchanged_denial(
            400,
            decision="rejected",
            reason="   ",
        )

    def test_11_oversized_reason(self):
        self.unchanged_denial(
            422,
            decision="rejected",
            reason="x" * 501,
        )

    def test_12_rejected_reopening(self):
        self.unchanged_denial(
            400,
            decision="rejected",
            reason="Invalid evidence",
            reopen=True,
        )

    def test_13_duplicate_decision(self):
        self.assertEqual(self.decide().status_code, 200)

        self.unchanged_denial(
            409,
            label="employee2",
            decision="rejected",
            reason="Second decision",
        )

    def test_14_existing_audit(self):
        self.audit.create({
            "action": "correction_accepted",
            "actorUid": self.users["employee1"]["uid"],
        })

        self.unchanged_denial(409)

    def test_15_mismatched_citizen(self):
        self.request.update({
            "citizenId": self.users["other"]["uid"]
        })

        self.unchanged_denial(409)

    def test_16_mismatched_report(self):
        self.request.update({"reportId": "unrelated"})

        self.unchanged_denial(409)

    def test_17_unknown_reason_type(self):
        self.request.update({"reasonType": "unknown"})

        self.unchanged_denial(409)

    def test_18_location_cannot_reopen(self):
        self.request.update({
            "reasonType": "incorrect_location"
        })

        self.unchanged_denial(409, reopen=True)

    def test_19_category_cannot_reopen(self):
        self.request.update({
            "reasonType": "incorrect_category"
        })

        self.unchanged_denial(409, reopen=True)

    def test_20_unapproved_cannot_reopen(self):
        self.report.update({"reviewStatus": "pending"})

        self.unchanged_denial(409, reopen=True)

    def test_21_unresolved_cannot_reopen(self):
        self.report.update({"status": "in_progress"})

        self.unchanged_denial(409, reopen=True)

    def test_22_missing_resolution_timestamp(self):
        self.report.update({"resolvedAt": None})

        self.unchanged_denial(409, reopen=True)

    def test_23_unassigned_city(self):
        self.report.update({"cityId": None})

        self.unchanged_denial(403)

    def test_24_forged_fields(self):
        for field in (
            "actorUid",
            "employeeId",
            "citizenId",
            "cityId",
            "reasonType",
            "imagePublicId",
            "decidedAt",
            "status",
        ):
            with self.subTest(field=field):
                self.unchanged_denial(
                    422,
                    extra={field: "forged"},
                )

    def test_25_legacy_correction(self):
        self.request.update({
            "hasImage": firestore.DELETE_FIELD,
            "imagePublicId": firestore.DELETE_FIELD,
            "imageFormat": firestore.DELETE_FIELD,
        })

        response = self.decide()

        self.assertEqual(response.status_code, 200)

        request = self.request.get().to_dict()

        self.assertEqual(request["status"], "accepted")
        self.assertNotIn("hasImage", request)
        self.assertNotIn("imagePublicId", request)
        self.assertTrue(self.audit.get().exists)

    def test_26_missing_request(self):
        self.request.delete()

        self.unchanged_denial(404)

    def test_27_no_automatic_location_change(self):
        self.request.update({
            "reasonType": "incorrect_location"
        })

        original = self.report.get().to_dict()

        response = self.decide()

        self.assertEqual(response.status_code, 200)

        self.assertEqual(
            self.report.get().to_dict(),
            original,
        )

    def test_28_no_automatic_category_change(self):
        self.request.update({
            "reasonType": "incorrect_category"
        })

        original = self.report.get().to_dict()

        response = self.decide()

        self.assertEqual(response.status_code, 200)

        self.assertEqual(
            self.report.get().to_dict(),
            original,
        )

    def test_29_atomic_rollback(self):
        before = self.state()

        conflict = self.db.collection("reports").document()
        self.reports.append(conflict)

        conflict.create({
            "marker": "existing",
            "cityId": "amman",
        })

        original_conflict = conflict.get().to_dict()

        @firestore.transactional
        def force_failure(transaction):
            apply_decision(
                transaction=transaction,
                db=self.db,
                uid=self.users["employee1"]["uid"],
                report_id=self.report.id,
                request_id=self.request.id,
                decision="accepted",
                reopen_resolved=True,
            )

            transaction.create(
                conflict,
                {"marker": "forced-conflict"},
            )

        with self.assertRaises(AlreadyExists):
            force_failure(self.db.transaction())

        self.assertEqual(self.state(), before)

        self.assertFalse(self.audit.get().exists)

        self.assertEqual(
            conflict.get().to_dict(),
            original_conflict,
        )

        print("\nPASS | Decision rollback confirmed")

    def test_30_concurrent_opposite_decisions(self):
        before = self.state()

        barrier = threading.Barrier(2)

        def worker(label, payload):
            with TestClient(self.app) as local_client:
                barrier.wait(timeout=15)

                response = local_client.post(
                    self.url,
                    headers=self.users[label]["headers"],
                    json=payload,
                )

                return label, response.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            accept = pool.submit(
                worker,
                "employee1",
                {
                    "decision": "accepted",
                    "reopenResolved": True,
                },
            )

            reject = pool.submit(
                worker,
                "employee2",
                {
                    "decision": "rejected",
                    "decisionReason": "Insufficient evidence",
                },
            )

            results = [
                accept.result(timeout=120),
                reject.result(timeout=120),
            ]

        statuses = sorted(code for _, code in results)

        print("\nConcurrent decision results:", statuses)

        self.assertEqual(statuses, [200, 409])

        winner = next(
            label for label, code in results
            if code == 200
        )

        outcome = (
            "accepted"
            if winner == "employee1"
            else "rejected"
        )

        result = self.state()
        report, request, audit = result

        self.assertEqual(request["status"], outcome)

        self.verify_audit(
            before,
            result,
            winner,
            outcome,
        )

        if outcome == "accepted":
            self.assertTrue(request["reopened"])
            self.assertEqual(report["status"], "in_progress")
            self.assertIsNone(report["resolvedAt"])
            self.assertIsNone(report["citizenConfirmedAt"])

            self.assertEqual(
                report["lastCorrectionRequestId"],
                self.request.id,
            )
        else:
            self.assertFalse(request["reopened"])
            self.assertEqual(report, before[0])

        print("PASS | Exactly one decision committed")
        print("PASS | Exactly one audit created")

    def test_31_concurrent_identical_decisions(self):
        barrier = threading.Barrier(2)

        def worker(label):
            with TestClient(self.app) as local_client:
                barrier.wait(timeout=15)

                response = local_client.post(
                    self.url,
                    headers=self.users[label]["headers"],
                    json={"decision": "accepted"},
                )

                return response.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [
                pool.submit(worker, label)
                for label in ("employee1", "employee2")
            ]

            results = sorted(
                future.result(timeout=120)
                for future in futures
            )

        print("\nDuplicate decision results:", results)

        self.assertEqual(results, [200, 409])

        self.assertEqual(
            len(list(self.request.collection("audit").stream())),
            1,
        )

        self.assertEqual(
            self.request.get().to_dict()["status"],
            "accepted",
        )

    def test_32_citizen_submission_to_employee_decision(self):
        response = self.client.post(
            f"/reports/{self.report.id}/correction-requests",
            headers=self.users["citizen"]["headers"],
            files=[
                ("reasonType", (None, "incorrect_status")),
                ("reason", (None, "The issue remains unresolved.")),
            ],
        )

        self.assertEqual(response.status_code, 201)

        result = response.json()

        self.assertFalse(result["hasImage"])

        request_id = result["requestId"]

        request_ref = self.report.collection(
            "correctionRequests"
        ).document(request_id)

        self.assertEqual(
            request_ref.get().to_dict()["status"],
            "pending",
        )

        decision = self.client.post(
            f"/reports/{self.report.id}"
            f"/correction-requests/{request_id}/decision",
            headers=self.users["employee1"]["headers"],
            json={
                "decision": "accepted",
                "reopenResolved": True,
            },
        )

        self.assertEqual(decision.status_code, 200)

        saved = request_ref.get().to_dict()
        parent = self.report.get().to_dict()

        self.assertEqual(saved["status"], "accepted")
        self.assertTrue(saved["reopened"])
        self.assertFalse(saved["hasImage"])
        self.assertEqual(parent["status"], "in_progress")
        self.assertEqual(parent["lastCorrectionRequestId"], request_id)

        audit = request_ref.collection(
            "audit"
        ).document("decision").get()

        self.assertTrue(audit.exists)

        self.assertEqual(
            audit.to_dict()["action"],
            "correction_accepted",
        )

        print("\nPASS | Citizen submission to employee reopening")


if __name__ == "__main__":
    unittest.main(verbosity=2)

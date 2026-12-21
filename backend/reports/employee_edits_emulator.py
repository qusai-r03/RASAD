import os
import re
import sys
import uuid
import secrets
import logging
import threading

from datetime import datetime
from concurrent.futures import ThreadPoolExecutor

import requests
import firebase_admin

from firebase_admin import auth, firestore, credentials
from google.auth.credentials import AnonymousCredentials
from google.api_core.exceptions import AlreadyExists

from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.reports.employee_edit_routes import router
from backend.reports.employee_edits import apply_edit


PROJECT = "demo-rasd"

logging.disable(logging.CRITICAL)


def emulator_host(name):
    value = os.environ.get(name, "")

    match = re.fullmatch(
        r"127\.0\.0\.1:(\d{1,5})",
        value,
    )

    if not match or not 1 <= int(match.group(1)) <= 65535:
        raise RuntimeError(
            f"Emulator isolation failed: {name}"
        )

    return value


class EmulatorCredentials(credentials.Base):
    def get_credential(self):
        return AnonymousCredentials()


def main():
    auth_host = emulator_host("FIREBASE_AUTH_EMULATOR_HOST")
    firestore_host = emulator_host("FIRESTORE_EMULATOR_HOST")

    if os.environ.get("GCLOUD_PROJECT", PROJECT) != PROJECT:
        raise RuntimeError("Unexpected Firebase project")

    os.environ["GCLOUD_PROJECT"] = PROJECT
    os.environ["GOOGLE_CLOUD_PROJECT"] = PROJECT

    firebase_app = firebase_admin.initialize_app(
        EmulatorCredentials(),
        {"projectId": PROJECT},
    )

    db = firestore.client(app=firebase_app)

    if db.project != PROJECT:
        raise RuntimeError("Incorrect Firestore project")

    app = FastAPI()
    app.include_router(router)

    client = TestClient(app)

    run_id = uuid.uuid4().hex[:12]

    users = {}
    profiles = []
    reports = []
    failures = []
    passed = 0
    stage = "Initialization"

    fields = (
        "priority",
        "officialCategory",
        "status",
        "workStartedAt",
        "resolvedAt",
        "citizenConfirmedAt",
    )

    def check(name, condition, detail=""):
        nonlocal passed

        if condition:
            passed += 1
            print(f"PASS | {name} {detail}", flush=True)
        else:
            failures.append(name)
            print(f"FAIL | {name} {detail}", flush=True)

    def account(label, city="amman", status="active", role="employee"):
        response = requests.post(
            f"http://{auth_host}/identitytoolkit.googleapis.com"
            "/v1/accounts:signUp",
            params={"key": "demo-key"},
            json={
                "email": f"{label}-{run_id}@example.com",
                "password": secrets.token_urlsafe(24),
                "returnSecureToken": True,
            },
            timeout=20,
        )

        if response.status_code != 200:
            raise RuntimeError(
                f"Signup HTTP {response.status_code}"
            )

        result = response.json()
        uid = result["localId"]

        users[label] = {
            "uid": uid,
            "headers": {
                "Authorization": "Bearer " + result["idToken"]
            },
        }

        collection = (
            "employees" if role == "employee" else "citizens"
        )

        ref = db.collection(collection).document(uid)
        profiles.append(ref)

        profile = {
            "role": role,
            "accountStatus": status,
        }

        if role == "employee":
            profile["cityId"] = city

        ref.create(profile)

        return uid

    def create_report(label, **overrides):
        ref = db.collection("reports").document(
            f"w4edit_{run_id}_{label}"
        )

        reports.append(ref)

        data = {
            "citizenId": users["citizen"]["uid"],
            "cityId": "amman",
            "cityName": "Amman",
            "areaId": None,
            "areaName": None,
            "reviewStatus": "approved",
            "status": "pending",
            "category": "garbage",
            "officialCategory": "pothole",
            "priority": "low",
            "description": "Temporary employee integration test",
            "createdAt": firestore.SERVER_TIMESTAMP,
            "workStartedAt": None,
            "resolvedAt": None,
            "citizenConfirmedAt": None,
        }

        data.update(overrides)
        ref.create(data)

        return ref

    def patch_report(label, ref, endpoint, payload):
        return client.patch(
            f"/reports/{ref.id}/{endpoint}",
            headers=users[label]["headers"],
            json=payload,
        )

    def events(ref):
        return {
            snapshot.id: snapshot.to_dict()
            for snapshot in ref.collection("auditHistory").stream()
        }

    def values(data):
        return {
            field: data.get(field)
            for field in fields
        }

    def verify_edit(
        label,
        ref,
        endpoint,
        payload,
        action,
    ):
        before = ref.get().to_dict()
        previous = events(ref)

        response = patch_report(
            label,
            ref,
            endpoint,
            payload,
        )

        check(
            f"{action} API",
            response.status_code == 200,
            f"HTTP {response.status_code}",
        )

        if response.status_code != 200:
            raise RuntimeError(
                f"{action} HTTP {response.status_code}"
            )

        result = response.json()

        after = ref.get().to_dict()
        history = events(ref)

        audit_id = result["auditId"]
        event = history.get(audit_id)

        check(
            f"{action} exactly one new audit",
            len(history) == len(previous) + 1
            and audit_id not in previous
            and event is not None,
        )

        if event is None:
            raise RuntimeError("Missing audit")

        check(
            f"{action} lastAuditId",
            after.get("lastAuditId") == audit_id,
        )

        check(
            f"{action} actor and city",
            event.get("actorUid") == users[label]["uid"]
            and event.get("cityId") == "amman"
            and event.get("reportId") == ref.id
            and event.get("action") == action,
        )

        check(
            f"{action} oldValues",
            event.get("oldValues") == values(before),
        )

        check(
            f"{action} newValues",
            event.get("newValues") == values(after),
        )

        check(
            f"{action} server audit timestamp",
            isinstance(event.get("createdAt"), datetime),
        )

        check(
            f"{action} original information preserved",
            all(
                before.get(key) == after.get(key)
                for key in (
                    "citizenId",
                    "category",
                    "cityId",
                    "cityName",
                    "description",
                    "createdAt",
                    "reviewStatus",
                )
            ),
        )

        check(
            f"{action} previous audits preserved",
            all(
                history.get(key) == data
                for key, data in previous.items()
            ),
        )

        return after, event

    def denied(
        label,
        ref,
        endpoint,
        payload,
        expected,
        description,
    ):
        before = ref.get().to_dict()
        history = events(ref)

        response = patch_report(
            label,
            ref,
            endpoint,
            payload,
        )

        check(
            description,
            response.status_code == expected,
            f"HTTP {response.status_code}",
        )

        check(
            description + " leaves database unchanged",
            ref.get().to_dict() == before
            and events(ref) == history,
        )

    print("\n===== W4 EMPLOYEE EDIT INTEGRATION =====")
    print("Project:", PROJECT)
    print("Auth Emulator:", auth_host)
    print("Firestore Emulator:", firestore_host)
    print("Production Firebase access: DISABLED\n")

    try:
        stage = "Creating isolated accounts"

        account("employee1")
        account("employee2")
        account("foreign", city="irbid")
        account("inactive", status="inactive")
        account("suspended", status="suspended")
        account("citizen", role="citizen")

        check("Six isolated accounts created", len(users) == 6)

        stage = "Firebase token verification"

        token = users["employee1"]["headers"][
            "Authorization"
        ].split(" ", 1)[1]

        decoded = auth.verify_id_token(
            token,
            check_revoked=True,
        )

        check(
            "Firebase emulator employee token verified",
            decoded["uid"] == users["employee1"]["uid"],
        )

        ref = create_report("normal")

        print("\n===== AUTHORIZATION =====")

        stage = "Employee access restrictions"

        for label in (
            "foreign",
            "inactive",
            "suspended",
            "citizen",
        ):
            denied(
                label,
                ref,
                "priority",
                {"priority": "high"},
                403,
                f"{label} editing denied",
            )

        pending = create_report(
            "pendingreview",
            reviewStatus="pending",
        )

        rejected = create_report(
            "rejected",
            reviewStatus="rejected",
        )

        unassigned = create_report(
            "unassigned",
            cityId=None,
        )

        denied(
            "employee1",
            pending,
            "priority",
            {"priority": "high"},
            409,
            "Unapproved complaint denied",
        )

        denied(
            "employee1",
            rejected,
            "category",
            {"officialCategory": "stray_dogs"},
            409,
            "Rejected complaint denied",
        )

        denied(
            "employee1",
            unassigned,
            "priority",
            {"priority": "high"},
            403,
            "Unassigned city denied",
        )

        print("\n===== INPUT PROTECTION =====")

        stage = "Input validation"

        invalid_requests = [
            (
                "priority",
                {"priority": "critical"},
                "Invalid priority",
            ),
            (
                "category",
                {"officialCategory": "other"},
                "Invalid category",
            ),
            (
                "status",
                {"status": "pending"},
                "Forbidden status",
            ),
            (
                "priority",
                {"priority": "high", "cityId": "irbid"},
                "Forged city",
            ),
            (
                "priority",
                {"priority": "high", "employeeId": "fake"},
                "Forged employee",
            ),
            (
                "category",
                {"category": "garbage"},
                "Original category modification",
            ),
            (
                "status",
                {"status": "resolved", "lastAuditId": "fake"},
                "Forged audit reference",
            ),
        ]

        for endpoint, payload, description in invalid_requests:
            denied(
                "employee1",
                ref,
                endpoint,
                payload,
                422,
                description,
            )

        print("\n===== PRIORITY AND CATEGORY =====")

        stage = "Priority update"

        after, event = verify_edit(
            "employee1",
            ref,
            "priority",
            {"priority": "high"},
            "priority_changed",
        )

        check(
            "Priority persisted",
            after["priority"] == "high",
        )

        denied(
            "employee1",
            ref,
            "priority",
            {"priority": "high"},
            409,
            "Duplicate priority denied",
        )

        stage = "Category update"

        after, event = verify_edit(
            "employee2",
            ref,
            "category",
            {"officialCategory": "stray_dogs"},
            "category_corrected",
        )

        check(
            "Official category persisted",
            after["officialCategory"] == "stray_dogs",
        )

        check(
            "Original citizen category preserved",
            after["category"] == "garbage",
        )

        print("\n===== STATUS LIFECYCLE =====")

        stage = "Status progression"

        denied(
            "employee1",
            ref,
            "status",
            {"status": "resolved"},
            409,
            "Skipping in_progress denied",
        )

        after, event = verify_edit(
            "employee1",
            ref,
            "status",
            {"status": "in_progress"},
            "resolution_changed",
        )

        check(
            "Work start timestamp persisted",
            isinstance(after["workStartedAt"], datetime)
            and after["resolvedAt"] is None,
        )

        check(
            "Work start and audit share commit timestamp",
            after["workStartedAt"] == event["createdAt"],
        )

        started = after["workStartedAt"]

        denied(
            "employee2",
            ref,
            "status",
            {"status": "in_progress"},
            409,
            "Duplicate work start denied",
        )

        after, event = verify_edit(
            "employee2",
            ref,
            "status",
            {"status": "resolved"},
            "resolution_changed",
        )

        check(
            "Resolution timestamp persisted",
            isinstance(after["resolvedAt"], datetime)
            and after["workStartedAt"] == started,
        )

        check(
            "Resolution and audit share commit timestamp",
            after["resolvedAt"] == event["createdAt"],
        )

        check(
            "Citizen confirmation remains untouched",
            after["citizenConfirmedAt"] is None,
        )

        denied(
            "employee1",
            ref,
            "status",
            {"status": "in_progress"},
            409,
            "Direct reopening denied",
        )

        check(
            "Exactly four successful edits persisted",
            len(events(ref)) == 4,
        )

        print("\n===== ATOMIC ROLLBACK =====")

        stage = "Transaction rollback"

        rollback_ref = create_report("rollback")
        conflict_ref = create_report("rollback_conflict")
        original = rollback_ref.get().to_dict()
        conflict_original = conflict_ref.get().to_dict()

        @firestore.transactional
        def force_failure(transaction):
            apply_edit(
                transaction,
                db,
                users["employee1"]["uid"],
                rollback_ref.id,
                "priority",
                "high",
            )

            transaction.create(
                conflict_ref,
                {"forcedFailure": True},
            )

        rejected_commit = False

        try:
            force_failure(db.transaction())
        except AlreadyExists:
            rejected_commit = True
            print("Expected document conflict confirmed.")

        except Exception as exc:
            print("Unexpected rollback exception:", type(exc).__name__)
            if hasattr(exc, "code"):
                print("Error code:", exc.code)
            if hasattr(exc, "message"):
                print("Details:", str(exc.message)[:400])
            rejected_commit = False

        check(
            "Deliberately invalid transaction rejected",
            rejected_commit,
        )

        check(
            "Failed transaction leaves report unchanged",
            rollback_ref.get().to_dict() == original,
        )

        check(
            "Failed transaction leaves no orphan audit",
            len(events(rollback_ref)) == 0,
        )

        check(
            "Conflict document remains unchanged",
            conflict_ref.get().to_dict() == conflict_original,
        )

        print("\n===== CONCURRENT EMPLOYEE EDITS =====")

        stage = "Concurrent independent updates"

        concurrent_ref = create_report("concurrent")
        original = concurrent_ref.get().to_dict()

        barrier = threading.Barrier(2)

        def concurrent_edit(label, endpoint, payload):
            with TestClient(app) as local_client:
                barrier.wait(timeout=15)

                response = local_client.patch(
                    f"/reports/{concurrent_ref.id}/{endpoint}",
                    headers=users[label]["headers"],
                    json=payload,
                )

                return response.status_code

        with ThreadPoolExecutor(max_workers=2) as pool:
            first = pool.submit(
                concurrent_edit,
                "employee1",
                "priority",
                {"priority": "high"},
            )

            second = pool.submit(
                concurrent_edit,
                "employee2",
                "category",
                {"officialCategory": "damaged_sidewalk"},
            )

            results = [
                first.result(timeout=120),
                second.result(timeout=120),
            ]

        check(
            "Both concurrent employee requests succeeded",
            results == [200, 200],
            str(results),
        )

        current = concurrent_ref.get().to_dict()
        history = events(concurrent_ref)

        check(
            "Concurrent edits preserved both changes",
            current["priority"] == "high"
            and current["officialCategory"] == "damaged_sidewalk",
        )

        check(
            "Concurrent edits created exactly two audits",
            len(history) == 2,
        )

        check(
            "Concurrent original category preserved",
            current["category"] == "garbage",
        )

        last_id = current.get("lastAuditId")

        check(
            "Concurrent lastAuditId exists",
            last_id in history,
        )

        if len(history) == 2 and last_id in history:
            last_event = history[last_id]

            earlier_event = next(
                event
                for key, event in history.items()
                if key != last_id
            )

            check(
                "First audit matches initial database state",
                earlier_event["oldValues"] == values(original),
            )

            check(
                "Concurrent audit history is continuous",
                earlier_event["newValues"] == last_event["oldValues"],
            )

            check(
                "Final audit matches final database state",
                last_event["newValues"] == values(current),
            )

            check(
                "Both employee identities recorded",
                {
                    event["actorUid"]
                    for event in history.values()
                } == {
                    users["employee1"]["uid"],
                    users["employee2"]["uid"],
                },
            )

        print("\n===== DUPLICATE CONCURRENT STATUS =====")

        stage = "Concurrent duplicate status"

        concurrent_ref = create_report("duplicate")
        barrier = threading.Barrier(2)

        with ThreadPoolExecutor(max_workers=2) as pool:
            futures = [
                pool.submit(
                    concurrent_edit,
                    label,
                    "status",
                    {"status": "in_progress"},
                )
                for label in ("employee1", "employee2")
            ]

            statuses = sorted(
                future.result(timeout=120)
                for future in futures
            )

        check(
            "Only one employee starts work",
            statuses == [200, 409],
            str(statuses),
        )

        duplicate_data = concurrent_ref.get().to_dict()
        duplicate_history = events(concurrent_ref)

        check(
            "Duplicate status creates one audit only",
            len(duplicate_history) == 1,
        )

        check(
            "Duplicate status preserves valid complaint state",
            duplicate_data["status"] == "in_progress"
            and isinstance(duplicate_data["workStartedAt"], datetime)
            and duplicate_data["resolvedAt"] is None
            and duplicate_data.get("lastAuditId") in duplicate_history,
        )

    except Exception as exc:
        failures.append(stage)

        print("\nFAILED STAGE:", stage)
        print("Exception:", type(exc).__name__)

        if isinstance(exc, (RuntimeError, ValueError)):
            print("Details:", str(exc)[:350])

        import traceback

        for frame in traceback.extract_tb(exc.__traceback__)[-6:]:
            print(
                "Location:",
                os.path.basename(frame.filename),
                "line",
                frame.lineno,
                frame.name,
            )

    finally:
        print("\n===== EMULATOR CLEANUP =====")

        try:
            for ref in reports:
                for audit in ref.collection("auditHistory").stream():
                    audit.reference.delete()

                ref.delete()

            for profile in profiles:
                profile.delete()

            check(
                "Temporary Firestore reports removed",
                all(
                    not ref.get().exists
                    and not events(ref)
                    for ref in reports
                ),
            )

            check(
                "Temporary employee profiles removed",
                all(
                    not profile.get().exists
                    for profile in profiles
                ),
            )

        except Exception as exc:
            failures.append("Firestore cleanup")
            print("Firestore cleanup error:", type(exc).__name__)

        try:
            for user in users.values():
                auth.delete_user(user["uid"])

            temporary_ids = {
                user["uid"] for user in users.values()
            }

            check(
                "Temporary Auth accounts removed",
                all(
                    user.uid not in temporary_ids
                    for user in auth.list_users().iterate_all()
                ),
            )

        except Exception as exc:
            failures.append("Auth cleanup")
            print("Auth cleanup error:", type(exc).__name__)

        client.close()
        firebase_admin.delete_app(firebase_app)

    print("\n===== FINAL EMPLOYEE INTEGRATION RESULT =====")
    print("Passed:", passed)
    print("Failed:", len(failures))

    if failures:
        for failure in failures:
            print(" -", failure)

        print("EMPLOYEE EDIT INTEGRATION: FAILED")
        sys.exit(1)

    print("EMPLOYEE EDIT INTEGRATION: PASS")


if __name__ == "__main__":
    main()

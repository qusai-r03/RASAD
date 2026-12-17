import os
import re
import sys
import json
import uuid
import threading
import urllib.request
import urllib.error

from concurrent.futures import ThreadPoolExecutor

from google.auth.credentials import AnonymousCredentials
from google.cloud.firestore_v1 import Client
from google.cloud import firestore
from google.api_core.exceptions import AlreadyExists, InvalidArgument

from backend.auth.registration_store import (
    register_citizen,
    RegistrationConflict,
)
from backend.auth.schemas import CompleteCitizenRegistrationRequest


PROJECT = "demo-rasd"

host = os.environ.get("FIRESTORE_EMULATOR_HOST", "")
auth_host = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "")

for address in (host, auth_host):
    if not re.fullmatch(r"127\.0\.0\.1:[0-9]+", address):
        raise RuntimeError("Local emulator required")

for key in ("GCLOUD_PROJECT", "GOOGLE_CLOUD_PROJECT"):
    value = os.environ.get(key)

    if value and value != PROJECT:
        raise RuntimeError("Unexpected Firebase project")

os.environ["GOOGLE_CLOUD_PROJECT"] = PROJECT
os.environ["GCLOUD_PROJECT"] = PROJECT

db = Client(
    project=PROJECT,
    credentials=AnonymousCredentials(),
)

prefix = "z07d-" + uuid.uuid4().hex[:12]
created = set()
failures = []
passed = 0

lock_ref = db.collection(
    "_registrationLocks"
).document("citizenRegistration")


def check(name, condition, detail=""):
    global passed

    suffix = " | " + detail if detail else ""

    if condition:
        passed += 1
        print("PASS |", name + suffix, flush=True)
    else:
        failures.append(name)
        print("FAIL |", name + suffix, flush=True)


def uid(name):
    value = prefix + "-" + name
    created.add(value)
    return value


def data(number, phone=None):
    return CompleteCitizenRegistrationRequest(
        firstName="Test",
        lastName="Citizen",
        nationalId=f"{number:010d}",
        dateOfBirth="2000-05-15",
        phoneNumber=phone or f"+96279{number:07d}",
    )


def citizen(user_id):
    return db.collection("citizens").document(user_id)


def employee(user_id):
    return db.collection("employees").document(user_id)


def snapshot(reference):
    result = reference.get()
    return result.to_dict() if result.exists else None


def revision():
    current = snapshot(lock_ref)
    return current["revision"] if current else 0


def rejected(label, user_id, request):
    old_lock = snapshot(lock_ref)
    old_citizen = snapshot(citizen(user_id))
    old_employee = snapshot(employee(user_id))

    try:
        register_citizen(db, user_id, request)
        denied = False
    except RegistrationConflict:
        denied = True

    check(label + " rejected", denied)

    check(
        label + " preserves citizen",
        snapshot(citizen(user_id)) == old_citizen,
    )

    check(
        label + " preserves employee",
        snapshot(employee(user_id)) == old_employee,
    )

    check(
        label + " preserves lock",
        snapshot(lock_ref) == old_lock,
    )


def concurrent_test(label, left, right, expected):
    left_uid = uid(label + "-a")
    right_uid = uid(label + "-b")

    before = revision()
    barrier = threading.Barrier(2)

    def attempt(user_id, request):
        barrier.wait(timeout=20)

        try:
            register_citizen(db, user_id, request)
            return "created"
        except RegistrationConflict:
            return "conflict"
        except Exception as exc:
            import traceback

            details = [
                "===== CONCURRENCY DIAGNOSTIC =====",
                "Scenario: " + label,
            ]

            current = exc
            seen = set()

            while current is not None and id(current) not in seen:
                seen.add(id(current))

                message = str(current)
                message = re.sub(
                    r"\b[0-9]{10,}\b",
                    "[REDACTED]",
                    message,
                )

                details.append(
                    "Exception: " + type(current).__name__
                )

                details.append(
                    "Reason: " + message[:500]
                )

                for frame in traceback.extract_tb(
                    current.__traceback__
                )[-8:]:
                    details.append(
                        f"Location: {os.path.basename(frame.filename)} "
                        f"line {frame.lineno} {frame.name}"
                    )

                current = (
                    current.__cause__
                    or current.__context__
                )

            print("\n".join(details), flush=True)

            return type(exc).__name__

    with ThreadPoolExecutor(max_workers=2) as executor:
        first = executor.submit(attempt, left_uid, left)
        second = executor.submit(attempt, right_uid, right)

        results = [
            first.result(timeout=180),
            second.result(timeout=180),
        ]

    print("Concurrent outcomes:", sorted(results))

    documents = [
        snapshot(citizen(left_uid)),
        snapshot(citizen(right_uid)),
    ]

    existing = [item for item in documents if item is not None]

    check(
        label + " successful requests",
        results.count("created") == expected,
    )

    check(
        label + " controlled conflicts",
        results.count("conflict") == 2 - expected,
    )

    check(
        label + " exact document count",
        len(existing) == expected,
    )

    check(
        label + " correct lock increment",
        revision() == before + expected,
    )

    check(
        label + " correct roles",
        len(existing) == expected
        and all(item["role"] == "citizen" for item in existing),
    )

    check(
        label + " unique national IDs",
        len({item["nationalId"] for item in existing}) == expected,
    )

    check(
        label + " unique phones",
        len({item["phoneNumber"] for item in existing}) == expected,
    )


def request_http(url, method="GET", body=None, token=None):
    headers = {"Content-Type": "application/json"}

    if token:
        headers["Authorization"] = "Bearer " + token

    payload = None if body is None else json.dumps(body).encode()

    request = urllib.request.Request(
        url,
        data=payload,
        headers=headers,
        method=method,
    )

    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            return response.status, response.read()

    except urllib.error.HTTPError as exc:
        return exc.code, exc.read()


def create_auth_client(label):
    url = (
        f"http://{auth_host}/identitytoolkit.googleapis.com"
        "/v1/accounts:signUp?key=demo-key"
    )

    status, response = request_http(
        url,
        "POST",
        {
            "email": f"{prefix}-{label}@example.invalid",
            "password": uuid.uuid4().hex,
            "returnSecureToken": True,
        },
    )

    if status != 200:
        raise RuntimeError("Emulator account creation failed")

    account = json.loads(response)
    return account["localId"], account["idToken"]


def test_lock_access(label, token=None):
    base = (
        f"http://{host}/v1/projects/{PROJECT}"
        "/databases/(default)/documents/_registrationLocks"
    )

    url = base + "/citizenRegistration"
    original = snapshot(lock_ref)

    operations = [
        ("read", "GET", url, None),
        ("list", "GET", base, None),
        (
            "create",
            "PATCH",
            base + "/" + prefix,
            {"fields": {"revision": {"integerValue": "99"}}},
        ),
        (
            "modify",
            "PATCH",
            url,
            {"fields": {"revision": {"integerValue": "999"}}},
        ),
        ("delete", "DELETE", url, None),
    ]

    for action, method, target, payload in operations:
        status, _ = request_http(
            target,
            method,
            payload,
            token,
        )

        check(
            label + " lock " + action + " denied",
            status in (401, 403),
            f"HTTP {status}",
        )

    check(
        label + " lock unchanged",
        snapshot(lock_ref) == original,
    )

    unexpected = db.collection(
        "_registrationLocks"
    ).document(prefix)

    if unexpected.get().exists:
        unexpected.delete()

    if snapshot(lock_ref) != original:
        if original is None:
            lock_ref.delete()
        else:
            lock_ref.set(original)


print("\n===== W5-Z07D REGISTRATION INTEGRATION =====")
print("Project:", PROJECT)
print("Firestore emulator:", host)
print("Auth emulator:", auth_host)
print("Production Firebase access: DISABLED")

stage = "Initialization"
auth_accounts = []

try:
    if lock_ref.get().exists:
        raise RuntimeError("Expected a clean emulator")

    stage = "Successful registration"

    print("\n===== SUCCESSFUL REGISTRATION =====")

    first_uid = uid("first")
    first = data(1001)

    register_citizen(db, first_uid, first)

    profile = snapshot(citizen(first_uid))

    check("Citizen document created", profile is not None)
    check("Authenticated UID preserved", profile["uid"] == first_uid)
    check("National ID preserved", profile["nationalId"] == first.nationalId)
    check("Phone preserved", profile["phoneNumber"] == first.phoneNumber)
    check("First name preserved", profile["firstName"] == first.firstName)
    check("Last name preserved", profile["lastName"] == first.lastName)
    check("DOB preserved", profile["dateOfBirth"] == first.dateOfBirth)
    check("Citizen role assigned", profile["role"] == "citizen")
    check("Phone verified", profile["phoneVerified"] is True)

    check(
        "Identity verified",
        profile["identityVerificationStatus"] == "verified",
    )

    check("Server timestamp created", profile["createdAt"] is not None)
    check("Password excluded", "password" not in profile)
    check("Password confirmation excluded", "confirmPassword" not in profile)
    check("Employee profile absent", not employee(first_uid).get().exists)
    check("Lock initialized", revision() == 1)

    check(
        "Lock contains no personal information",
        set(snapshot(lock_ref)) == {"revision", "updatedAt"},
    )

    stage = "Citizen duplicate protection"

    print("\n===== CITIZEN DUPLICATE PROTECTION =====")

    rejected(
        "Duplicate citizen national ID",
        uid("duplicate-id"),
        data(1001, "+962780001002"),
    )

    rejected(
        "Duplicate citizen phone",
        uid("duplicate-phone"),
        data(1003, first.phoneNumber),
    )

    rejected(
        "Existing citizen UID",
        first_uid,
        data(1004),
    )

    stage = "Employee isolation"

    print("\n===== EMPLOYEE ISOLATION =====")

    employee_uid = uid("employee")
    employee_data = data(2001)

    employee(employee_uid).set({
        "uid": employee_uid,
        "nationalId": employee_data.nationalId,
        "phoneNumber": employee_data.phoneNumber,
        "role": "employee",
        "accountStatus": "active",
        "cityId": "test-city",
    })

    rejected(
        "Existing employee UID",
        employee_uid,
        data(2002),
    )

    rejected(
        "Duplicate employee national ID",
        uid("employee-id"),
        data(2001, "+962780002003"),
    )

    rejected(
        "Duplicate employee phone",
        uid("employee-phone"),
        data(2004, employee_data.phoneNumber),
    )

    stage = "Legacy phone compatibility"

    print("\n===== LEGACY PHONE COMPATIBILITY =====")

    for index, phone in enumerate([
        "0790003001",
        "962790003002",
        "00962790003003",
    ]):
        number = 3001 + index
        legacy_uid = uid(f"legacy-{index}")

        citizen(legacy_uid).set({
            "uid": legacy_uid,
            "nationalId": f"{number:010d}",
            "phoneNumber": phone,
            "role": "citizen",
        })

        rejected(
            f"Legacy phone format {index + 1}",
            uid(f"legacy-attempt-{index}"),
            data(3101 + index, f"+96279{number:07d}"),
        )

    stage = "Concurrent registrations"

    print("\n===== CONCURRENT DUPLICATE NATIONAL ID =====")

    concurrent_test(
        "same-id",
        data(4001),
        data(4001, "+962780004002"),
        1,
    )

    print("\n===== CONCURRENT DUPLICATE PHONE =====")

    concurrent_test(
        "same-phone",
        data(5001),
        data(5002, data(5001).phoneNumber),
        1,
    )

    print("\n===== CONCURRENT DISTINCT REGISTRATIONS =====")

    concurrent_test(
        "distinct",
        data(6001),
        data(6002),
        2,
    )

    stage = "Transaction rollback"

    print("\n===== TRANSACTION ROLLBACK =====")

    from backend.auth.registration_store import _write_citizen

    rollback_uid = uid("rollback")
    existing = citizen(first_uid)
    original = snapshot(existing)
    original_lock = snapshot(lock_ref)

    transaction = db.transaction()

    @firestore.transactional
    def force_conflict(tx):
        _write_citizen(
            tx,
            db,
            rollback_uid,
            data(7001),
        )

        tx.create(existing, {"forcedConflict": True})

    conflict = False

    try:
        force_conflict(transaction)

    except AlreadyExists:
        conflict = True

    except InvalidArgument as exc:
        message = str(exc).lower()

        if "already exists" in message or "already_exists" in message:
            conflict = True
        else:
            raise

    check("Intentional creation conflict rejected", conflict)

    check(
        "Failed transaction creates no citizen",
        not citizen(rollback_uid).get().exists,
    )

    check(
        "Failed transaction preserves lock",
        snapshot(lock_ref) == original_lock,
    )

    check(
        "Failed transaction preserves existing citizen",
        snapshot(existing) == original,
    )

    stage = "Client security"

    print("\n===== REGISTRATION LOCK CLIENT SECURITY =====")

    test_lock_access("Anonymous")

    for role in ("citizen", "employee"):
        account_uid, token = create_auth_client(role)

        auth_accounts.append(token)
        created.add(account_uid)

        reference = (
            citizen(account_uid)
            if role == "citizen"
            else employee(account_uid)
        )

        reference.set({
            "uid": account_uid,
            "role": role,
            "accountStatus": "active",
            "cityId": "test-city",
        })

        check(role + " emulator account created", bool(token))
        test_lock_access(role, token)

except Exception as exc:
    failures.append(stage)

    print("\nFAILED STAGE:", stage)
    print("Exception:", type(exc).__name__)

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
        batch = db.batch()

        for user_id in created:
            batch.delete(citizen(user_id))
            batch.delete(employee(user_id))

        batch.delete(lock_ref)

        batch.delete(
            db.collection("_registrationLocks").document(prefix)
        )

        batch.commit()

        check(
            "Temporary citizen profiles removed",
            all(not citizen(value).get().exists for value in created),
        )

        check(
            "Temporary employee profiles removed",
            all(not employee(value).get().exists for value in created),
        )

        check(
            "Temporary registration lock removed",
            not lock_ref.get().exists,
        )

    except Exception as exc:
        failures.append("Firestore cleanup")
        print("Cleanup error:", type(exc).__name__)

    try:
        deleted = True

        for token in auth_accounts:
            status, _ = request_http(
                f"http://{auth_host}/identitytoolkit.googleapis.com"
                "/v1/accounts:delete?key=demo-key",
                "POST",
                {"idToken": token},
            )

            if status != 200:
                deleted = False

        check("Temporary Auth accounts removed", deleted)

    except Exception as exc:
        failures.append("Auth cleanup")
        print("Auth cleanup error:", type(exc).__name__)

print("\n===== FINAL REGISTRATION INTEGRATION RESULTS =====")
print("Passed:", passed)
print("Failed:", len(failures))

if failures:
    for failure in failures:
        print("FAILED |", failure)

    print("W5-Z07D REGISTRATION INTEGRATION FAILED")
    sys.exit(1)

print("W5-Z07D REGISTRATION INTEGRATION PASSED")
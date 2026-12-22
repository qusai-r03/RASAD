"""W5-Z05B isolated Firebase authentication integration tests."""

import json
import os
import re
import secrets
import sys
import urllib.request
import urllib.error
import uuid

import firebase_admin

from firebase_admin import auth, credentials, firestore
from google.auth.credentials import AnonymousCredentials
from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.auth.session import router

PROJECT = "demo-rasd"

AUTH_HOST = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "")
DB_HOST = os.environ.get("FIRESTORE_EMULATOR_HOST", "")

for host in (AUTH_HOST, DB_HOST):
    if not re.fullmatch(r"127\.0\.0\.1:[0-9]{1,5}", host):
        raise SystemExit("STOP: Local Firebase emulators required.")

if os.environ.get("GCLOUD_PROJECT") != PROJECT:
    raise SystemExit("STOP: Incorrect project.")

os.environ["GOOGLE_CLOUD_PROJECT"] = PROJECT


class EmulatorCredential(credentials.Base):
    def get_credential(self):
        return AnonymousCredentials()


fb = firebase_admin.initialize_app(
    EmulatorCredential(),
    {"projectId": PROJECT}
)

db = firestore.client(app=fb)

if db.project != PROJECT:
    raise SystemExit("STOP: Unexpected Firestore project.")

app = FastAPI()
app.include_router(router)

client = TestClient(app)

passed = 0
failures = []
created_users = []
created_documents = []


def check(name, result, detail=""):
    global passed

    print(
        ("PASS" if result else "FAIL"),
        "|",
        name,
        detail,
        flush=True,
    )

    if result:
        passed += 1
    else:
        failures.append(name)


def sign_in(email, password):
    endpoint = (
        f"http://{AUTH_HOST}/identitytoolkit.googleapis.com"
        "/v1/accounts:signInWithPassword?key=demo-key"
    )

    payload = json.dumps({
        "email": email,
        "password": password,
        "returnSecureToken": True,
    }).encode()

    request = urllib.request.Request(
        endpoint,
        data=payload,
        headers={"Content-Type": "application/json"},
        method="POST",
    )

    with urllib.request.urlopen(request, timeout=15) as response:
        return json.load(response)["idToken"]


def create_account(national_id):
    email = f"{national_id}@rasd.invalid"
    password = secrets.token_urlsafe(24)

    user = auth.create_user(
        uid=uuid.uuid4().hex,
        email=email,
        password=password,
        app=fb,
    )

    created_users.append(user.uid)

    token = sign_in(email, password)

    return user.uid, email, token


def save_profile(uid, collection, national_id, role):
    reference = db.collection(collection).document(uid)

    data = {
        "nationalId": national_id,
        "role": role,
        "accountStatus": "active",
    }

    if collection == "employees":
        data["cityId"] = "amman"

    reference.create(data)
    created_documents.append(reference)

    return reference


def session(token, query=""):
    return client.get(
        "/auth/session" + query,
        headers={"Authorization": f"Bearer {token}"},
    )


def expect(name, response, status):
    check(
        name,
        response.status_code == status,
        f"HTTP {response.status_code}",
    )


print("\n===== W5-Z05B FIREBASE INTEGRATION =====")
print("Project:", PROJECT)
print("Auth emulator:", AUTH_HOST)
print("Firestore emulator:", DB_HOST)
print("Production Firebase access: DISABLED")

try:
    citizen_id = "9000000001"
    employee_id = "9000000002"

    citizen_uid, citizen_email, citizen_token = create_account(
        citizen_id
    )

    employee_uid, employee_email, employee_token = create_account(
        employee_id
    )

    check("Citizen account created", bool(citizen_uid))
    check("Employee account created", bool(employee_uid))

    citizen_ref = save_profile(
        citizen_uid, "citizens", citizen_id, "citizen"
    )

    employee_ref = save_profile(
        employee_uid, "employees", employee_id, "employee"
    )

    print("\n===== AUTHENTICATION =====")

    check(
        "Citizen Firebase token verified",
        auth.verify_id_token(
            citizen_token, check_revoked=True
        )["uid"] == citizen_uid,
    )

    check(
        "Employee Firebase token verified",
        auth.verify_id_token(
            employee_token, check_revoked=True
        )["uid"] == employee_uid,
    )

    expect(
        "Anonymous request denied",
        client.get("/auth/session"),
        401,
    )

    expect(
        "Invalid token denied",
        session("invalid-token"),
        401,
    )

    try:
        sign_in(citizen_email, secrets.token_urlsafe(24))
        check("Incorrect password denied", False)
    except urllib.error.HTTPError as exc:
        check(
            "Incorrect password denied",
            exc.code in (400, 401),
            f"HTTP {exc.code}",
        )

    print("\n===== CITIZEN LOGIN =====")

    response = session(citizen_token)

    expect("Citizen login successful", response, 200)

    data = response.json()

    check("Citizen role detected", data.get("role") == "citizen")
    check("Correct citizen UID", data.get("uid") == citizen_uid)
    check("National ID protected", "nationalId" not in data)
    check("Password protected", "password" not in data)
    check("Email protected", "email" not in data)

    check(
        "Session caching disabled",
        response.headers.get("cache-control") == "no-store",
    )

    print("\n===== EMPLOYEE LOGIN =====")

    response = session(employee_token)

    expect("Employee login successful", response, 200)

    data = response.json()

    check(
        "Employee role detected",
        data.get("role") == "employee",
    )

    check(
        "Correct employee UID",
        data.get("uid") == employee_uid,
    )

    print("\n===== ROLE PROTECTION =====")

    response = session(
        citizen_token,
        "?role=employee",
    )

    check(
        "Citizen cannot select employee role",
        response.status_code == 200
        and response.json().get("role") == "citizen",
    )

    response = session(
        employee_token,
        "?role=citizen",
    )

    check(
        "Employee cannot impersonate citizen",
        response.status_code == 200
        and response.json().get("role") == "employee",
    )

    missing_uid, _, missing_token = create_account(
        "9000000003"
    )

    expect(
        "Missing Firestore profile denied",
        session(missing_token),
        403,
    )

    duplicate = save_profile(
        citizen_uid,
        "employees",
        citizen_id,
        "employee",
    )

    expect(
        "Conflicting account roles denied",
        session(citizen_token),
        403,
    )

    duplicate.delete()

    citizen_ref.update({
        "nationalId": "9000000099"
    })

    expect(
        "Citizen National ID mismatch denied",
        session(citizen_token),
        403,
    )

    citizen_ref.update({
        "nationalId": citizen_id
    })

    employee_ref.update({
        "nationalId": "9000000098"
    })

    expect(
        "Employee National ID mismatch denied",
        session(employee_token),
        403,
    )

    employee_ref.update({
        "nationalId": employee_id
    })

    citizen_ref.update({
        "role": "employee"
    })

    expect(
        "Forged citizen role denied",
        session(citizen_token),
        403,
    )

    citizen_ref.update({
        "role": "citizen"
    })

    employee_ref.update({
        "role": "admin"
    })

    expect(
        "Forged administrator role denied",
        session(employee_token),
        403,
    )

    employee_ref.update({
        "role": "employee"
    })

    print("\n===== FINAL ACCOUNT INTEGRITY =====")

    expect(
        "Citizen login restored",
        session(citizen_token),
        200,
    )

    expect(
        "Employee login restored",
        session(employee_token),
        200,
    )

except Exception as exc:
    failures.append("Unexpected integration error")

    print(
        "Integration exception:",
        type(exc).__name__,
        flush=True,
    )

    import traceback

    for frame in traceback.extract_tb(exc.__traceback__)[-5:]:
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
        for reference in created_documents:
            reference.delete()

        check(
            "Temporary Firestore profiles removed",
            all(
                not reference.get().exists
                for reference in created_documents
            ),
        )
    except Exception as exc:
        failures.append("Firestore cleanup")
        print("Cleanup error:", type(exc).__name__)

    try:
        for uid in created_users:
            auth.delete_user(uid, app=fb)

        check("Temporary Auth accounts deletion acknowledged", True)

    except Exception as exc:
        failures.append("Auth cleanup")
        print("Cleanup error:", type(exc).__name__)

    client.close()
    firebase_admin.delete_app(fb)

print("\n===== FINAL AUTHENTICATION RESULTS =====")
print("Passed:", passed)
print("Failed:", len(failures))

if failures:
    for failure in failures:
        print("FAILED:", failure)

    sys.exit(1)

print("W5-Z05B AUTHENTICATION INTEGRATION PASSED")
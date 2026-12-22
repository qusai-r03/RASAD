from datetime import datetime, timedelta, timezone
import time
import os
import sys
import re
import json
import uuid
import secrets
import traceback
import urllib.request
import urllib.error
import urllib.parse

from unittest.mock import patch

PROJECT = "demo-rasd"

AUTH_HOST = os.environ.get("FIREBASE_AUTH_EMULATOR_HOST", "")
STORE_HOST = os.environ.get("FIRESTORE_EMULATOR_HOST", "")

for host in (AUTH_HOST, STORE_HOST):
    if not re.fullmatch(r"127\.0\.0\.1:[0-9]+", host):
        raise RuntimeError("Isolated local emulators required")

for key in ("GCLOUD_PROJECT", "GOOGLE_CLOUD_PROJECT"):
    value = os.environ.get(key)

    if value and value != PROJECT:
        raise RuntimeError("Unexpected Firebase project")

os.environ["GCLOUD_PROJECT"] = PROJECT
os.environ["GOOGLE_CLOUD_PROJECT"] = PROJECT

import firebase_admin

from firebase_admin import auth, firestore
from google.auth.credentials import AnonymousCredentials
from fastapi import FastAPI
from fastapi.testclient import TestClient

from backend.auth import routes
from backend.auth.registration_authorization import (
    authorization_reference,
)

from backend.auth.session import router as session_router

firebase_admin.initialize_app(
    AnonymousCredentials(),
    {"projectId": PROJECT},
)

db = firestore.client()

application = FastAPI()
application.include_router(routes.router)
application.include_router(session_router)

client = TestClient(
    application,
    raise_server_exceptions=True,
)

passed = 0
failures = []
stage = "Initialization"
uid = None
otp_requests = 0
ticket_ref = None


national_id = f"{secrets.randbelow(10**10):010d}"
phone = "+96279" + f"{secrets.randbelow(10**7):07d}"
password = "Test!" + uuid.uuid4().hex
email = national_id + "@rasd.invalid"

identity = {
    "firstName": "Test",
    "lastName": "Citizen",
    "nationalId": national_id,
    "dateOfBirth": "2000-05-15",
}

registration = {
    **identity,
    "phoneNumber": phone,
}

lock_ref = db.collection(
    "_registrationLocks"
).document("citizenRegistration")


def check(label, condition, detail=""):
    global passed

    suffix = f" | {detail}" if detail else ""

    if condition:
        passed += 1
        print("PASS |", label + suffix, flush=True)
    else:
        failures.append(label)
        print("FAIL |", label + suffix, flush=True)


def require(label, condition, detail=""):
    check(label, condition, detail)

    if not condition:
        raise RuntimeError("Required check failed")


def http(path, payload=None, form=False):
    url = f"http://{AUTH_HOST}{path}"

    if payload is None:
        request = urllib.request.Request(url)
    else:
        if form:
            data = urllib.parse.urlencode(payload).encode()
            content_type = "application/x-www-form-urlencoded"
        else:
            data = json.dumps(payload).encode()
            content_type = "application/json"

        request = urllib.request.Request(
            url,
            data=data,
            headers={"Content-Type": content_type},
            method="POST",
        )

    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            return response.status, json.loads(response.read())

    except urllib.error.HTTPError as exc:
        try:
            result = json.loads(exc.read())
        except Exception:
            result = {}

        return exc.code, result


def firebase_request(operation, payload):
    return http(
        "/identitytoolkit.googleapis.com/v1/accounts:"
        + operation
        + "?key=demo-key",
        payload,
    )


def error_name(result):
    value = result.get("error", {})

    if isinstance(value, dict):
        value = value.get("message", "unknown")

    value = str(value).split(":")[0]

    if re.fullmatch(r"[A-Z_]{3,80}", value):
        return value

    return "unavailable"


def authorization(token):
    return {"Authorization": "Bearer " + token}


def government_check(**kwargs):
    return (
        kwargs.get("national_id") == national_id
        and kwargs.get("first_name") == identity["firstName"]
        and kwargs.get("last_name") == identity["lastName"]
        and kwargs.get("date_of_birth") == identity["dateOfBirth"]
    )


def request_phone_code():
    global otp_requests

    otp_requests += 1

    if otp_requests > 1:
        raise RuntimeError("Unexpected second OTP request")

    status, response = firebase_request(
        "sendVerificationCode",
        {"phoneNumber": phone},
    )

    require(
        "OTP generation request accepted",
        status == 200 and bool(response.get("sessionInfo")),
        f"HTTP {status} {error_name(response) if status != 200 else ''}",
    )

    session_info = response["sessionInfo"]

    status, result = http(
        f"/emulator/v1/projects/{PROJECT}/verificationCodes"
    )

    require(
        "Emulator verification codes available",
        status == 200,
        f"HTTP {status}",
    )

    codes = [
        item for item in result.get("verificationCodes", [])
        if item.get("phoneNumber") == phone
        and item.get("sessionInfo") == session_info
    ]

    require("Matching OTP challenge found", len(codes) >= 1)

    code = codes[-1]["code"]

    require(
        "Generated OTP contains six digits",
        bool(re.fullmatch(r"[0-9]{6}", code)),
    )

    return session_info, code


print("\n===== W5-Z08E.4D REGISTRATION FLOW =====")
print("Project:", PROJECT)
print("Firebase Auth: EMULATOR")
print("Firestore: EMULATOR")
print("Government verification: CONTROLLED TEST DATA")
print("Production access: DISABLED")
print("Real SMS: DISABLED")
print("Credential printing: DISABLED")

try:
    stage = "Clean database"

    require(
        "Registration lock initially absent",
        not lock_ref.get().exists,
    )

    with patch.object(
        routes,
        "verify_government_citizen",
        side_effect=government_check,
    ):
        stage = "Government verification"

        print("\n===== GOVERNMENT VERIFICATION =====")

        response = client.post(
            "/auth/verify-citizen",
            json=identity,
        )

        require(
            "Matching citizen accepted",
            response.status_code == 200
            and response.json().get("verified") is True,
            f"HTTP {response.status_code}",
        )

        response = client.post(
            "/auth/verify-citizen",
            json={**identity, "firstName": "Incorrect"},
        )

        check(
            "Incorrect identity denied",
            response.status_code == 400,
            f"HTTP {response.status_code}",
        )

        response = client.post(
            "/auth/verify-citizen",
            json={**identity, "role": "employee"},
        )

        check(
            "Forged registration role denied",
            response.status_code == 422,
            f"HTTP {response.status_code}",
        )

        stage = "OTP generation"

        print("\n===== FIREBASE PHONE OTP =====")

        session_info, code = request_phone_code()

        wrong_code = "000000" if code != "000000" else "111111"

        status, result = firebase_request(
            "signInWithPhoneNumber",
            {
                "sessionInfo": session_info,
                "code": wrong_code,
            },
        )

        check(
            "Incorrect OTP rejected",
            status == 400,
            f"HTTP {status}",
        )

        stage = "Correct OTP"

        status, result = firebase_request(
            "signInWithPhoneNumber",
            {
                "sessionInfo": session_info,
                "code": code,
            },
        )

        require(
            "Correct OTP accepted",
            status == 200 and "idToken" in result,
            f"HTTP {status} {error_name(result) if status != 200 else ''}",
        )

        uid = result["localId"]
        phone_token = result["idToken"]

        check("Firebase UID generated", bool(uid))

        decoded = auth.verify_id_token(
            phone_token,
            check_revoked=True,
        )

        check(
            "Phone authentication provider confirmed",
            decoded.get("firebase", {}).get(
                "sign_in_provider"
            ) == "phone",
        )

        check(
            "Firebase token UID verified",
            decoded.get("uid") == uid,
        )

        user = auth.get_user(uid)

        check(
            "Verified Firebase phone matches",
            user.phone_number == phone,
        )

        check(
            "No Firestore profile before completion",
            not db.collection("citizens").document(uid).get().exists,
        )

        print("Testing token validity across linking timestamps...")
        time.sleep(2)

        print("\n===== TEMPORARY REGISTRATION AUTHORIZATION =====")

        stage = "Temporary authorization"

        response = client.post(
            "/auth/authorize-citizen",
            json=registration,
            headers=authorization(phone_token),
        )

        require(
            "Phone token authorizes registration",
            response.status_code == 200,
            f"HTTP {response.status_code}",
        )

        authorization_data = response.json()

        require(
            "Authorization approved",
            authorization_data.get("authorized") is True,
        )

        ticket = authorization_data.get(
            "registrationAuthorization"
        )

        require(
            "Valid authorization format",
            isinstance(ticket, str)
            and re.fullmatch(r"[A-Za-z0-9_-]{43}", ticket) is not None,
        )

        check(
            "Authorization limited to five minutes",
            authorization_data.get("expiresIn") == 300,
        )

        check(
            "Authorization response caching disabled",
            response.headers.get("cache-control") == "no-store",
        )

        ticket_ref = authorization_reference(db, uid)

        ticket_snapshot = ticket_ref.get()

        require(
            "Authorization stored in Firestore",
            ticket_snapshot.exists,
        )

        original_ticket = ticket_snapshot.to_dict()

        check(
            "Authorization initially unused",
            original_ticket.get("consumed") is False,
        )

        check(
            "Plaintext authorization not stored",
            ticket not in str(original_ticket),
        )

        check(
            "National ID not stored in authorization",
            national_id not in str(original_ticket),
        )

        check(
            "Phone not stored in authorization",
            phone not in str(original_ticket),
        )

        check(
            "One OTP request before password linking",
            otp_requests == 1,
        )

        stage = "Password linking"

        print("\n===== FIREBASE ACCOUNT LINKING =====")

        status, linked = firebase_request(
            "update",
            {
                "idToken": phone_token,
                "email": email,
                "password": password,
                "returnSecureToken": True,
            },
        )

        require(
            "Password credential linked",
            status == 200,
            f"HTTP {status} {error_name(linked) if status != 200 else ''}",
        )

        user = auth.get_user(uid)

        check(
            "Same Firebase UID preserved",
            user.uid == uid,
        )

        check(
            "National ID login identifier linked",
            user.email == email,
        )

        check(
            "Phone retained after linking",
            user.phone_number == phone,
        )

        providers = {
            item.provider_id for item in user.provider_data
        }

        check("Password provider present", "password" in providers)
        check("Phone provider present", "phone" in providers)

        stage = "Token refresh"

        print("\n===== TOKEN COMPATIBILITY =====")

        refresh_token = linked.get(
            "refreshToken",
            result.get("refreshToken"),
        )

        require("Refresh credential available", bool(refresh_token))

        status, refreshed = http(
            "/securetoken.googleapis.com/v1/token?key=demo-key",
            {
                "grant_type": "refresh_token",
                "refresh_token": refresh_token,
            },
            form=True,
        )

        require(
            "Token refresh successful",
            status == 200 and "id_token" in refreshed,
            f"HTTP {status} {error_name(refreshed) if status != 200 else ''}",
        )

        completion_token = refreshed["id_token"]

        refreshed_claims = auth.verify_id_token(
            completion_token,
            check_revoked=True,
        )

        check(
            "Refreshed UID unchanged",
            refreshed_claims.get("uid") == uid,
        )

        provider = refreshed_claims.get(
            "firebase", {}
        ).get("sign_in_provider")

        print(
            "Refreshed sign-in provider:",
            provider if provider in ("phone", "password") else "other",
        )

        check(
            "Refreshed token provider identified",
            provider in ("phone", "password"),
        )

        print("\n===== TOKEN SECURITY =====")

        stage = "Token security"

        try:
            original_claims = auth.verify_id_token(
                phone_token,
                check_revoked=True,
            )

            print("Original phone token remains valid.")

        except auth.RevokedIdTokenError:
            print("Original phone token revoked after credential linking.")

            response = client.post(
                "/auth/complete-citizen",
                json=registration,
                headers=authorization(phone_token),
            )

            check(
                "Revoked token correctly rejected",
                response.status_code == 401,
                f"HTTP {response.status_code}",
            )

        if provider == "password":
            response = client.post(
                "/auth/complete-citizen",
                json=registration,
                headers=authorization(completion_token),
            )

            check(
                "Password authentication cannot bypass OTP",
                response.status_code == 403,
                f"HTTP {response.status_code}",
            )

        check(
            "No profile created by rejected tokens",
            not db.collection("citizens").document(uid).get().exists,
        )

        print("\n===== SINGLE OTP AUTHORIZATION SECURITY =====")

        stage = "Authorization security"

        completion_headers = {
            **authorization(completion_token),
            "X-Registration-Authorization": ticket,
        }

        forged_ticket = (
            ("B" if ticket[0] == "A" else "A")
            + ticket[1:]
        )

        forged_headers = {
            **authorization(completion_token),
            "X-Registration-Authorization": forged_ticket,
        }

        response = client.post(
            "/auth/complete-citizen",
            json=registration,
            headers=forged_headers,
        )

        check(
            "Forged authorization rejected",
            response.status_code == 403,
            f"HTTP {response.status_code}",
        )

        check(
            "Forged authorization creates no profile",
            not db.collection("citizens").document(uid).get().exists,
        )

        check(
            "Forged authorization preserves real authorization",
            ticket_ref.get().to_dict() == original_ticket,
        )

        expired = dict(original_ticket)

        expired["issuedAt"] = (
            datetime.now(timezone.utc) - timedelta(minutes=10)
        )

        expired["expiresAt"] = (
            datetime.now(timezone.utc) - timedelta(minutes=5)
        )

        ticket_ref.set(expired)

        response = client.post(
            "/auth/complete-citizen",
            json=registration,
            headers=completion_headers,
        )

        check(
            "Expired authorization rejected",
            response.status_code == 403,
            f"HTTP {response.status_code}",
        )

        check(
            "Expired authorization creates no profile",
            not db.collection("citizens").document(uid).get().exists,
        )

        ticket_ref.set(original_ticket)

        response = client.post(
            "/auth/complete-citizen",
            json={
                **registration,
                "phoneNumber": "+962780000001",
            },
            headers=completion_headers,
        )

        check(
            "Modified phone rejected",
            response.status_code == 403,
            f"HTTP {response.status_code}",
        )

        response = client.post(
            "/auth/complete-citizen",
            json={
                **registration,
                "role": "employee",
            },
            headers=completion_headers,
        )

        check(
            "Forged employee role rejected",
            response.status_code == 422,
            f"HTTP {response.status_code}",
        )

        check(
            "Authorization remains available after rejected attempts",
            ticket_ref.get().to_dict() == original_ticket,
        )

        stage = "Backend registration"

        print("\n===== FASTAPI REGISTRATION =====")

        response = client.post(
            "/auth/complete-citizen",
            json=registration,
            headers=completion_headers,
        )

        require(
            "Backend registration accepted",
            response.status_code == 200,
            f"HTTP {response.status_code}",
        )

        response_data = response.json()

        check(
            "Registration success confirmed",
            response_data.get("success") is True,
        )

        check(
            "Backend UID matches Firebase",
            response_data.get("uid") == uid,
        )

        check(
            "Citizen role assigned by backend",
            response_data.get("role") == "citizen",
        )

        citizen_ref = db.collection("citizens").document(uid)

        profile = citizen_ref.get().to_dict()

        require("Citizen profile created", profile is not None)

        check("Stored UID correct", profile.get("uid") == uid)

        check(
            "Stored National ID correct",
            profile.get("nationalId") == national_id,
        )

        check(
            "Stored phone correct",
            profile.get("phoneNumber") == phone,
        )

        check(
            "Phone verification recorded",
            profile.get("phoneVerified") is True,
        )

        check(
            "Government verification recorded",
            profile.get("identityVerificationStatus") == "verified",
        )

        check(
            "No password in Firestore",
            "password" not in profile
            and "confirmPassword" not in profile,
        )

        check(
            "No employee profile created",
            not db.collection("employees").document(uid).get().exists,
        )

        check(
            "Registration timestamp exists",
            profile.get("createdAt") is not None,
        )

        print("\n===== ATOMIC AUTHORIZATION CONSUMPTION =====")

        consumed_record = ticket_ref.get().to_dict()

        require(
            "Authorization consumed with citizen creation",
            consumed_record is not None
            and consumed_record.get("consumed") is True,
        )

        check(
            "Consumed authorization retains identity binding",
            consumed_record.get("digest") == original_ticket["digest"],
        )

        check(
            "Authorization expiry not extended",
            consumed_record.get("expiresAt")
            == original_ticket["expiresAt"],
        )

        check(
            "Registration required only one OTP",
            otp_requests == 1,
        )

        stage = "Recovery and idempotency"

        print("\n===== REGISTRATION RECOVERY =====")

        original_profile = citizen_ref.get().to_dict()
        original_lock = lock_ref.get().to_dict()

        response = client.post(
            "/auth/complete-citizen",
            json=registration,
            headers=completion_headers,
        )

        check(
            "Repeated completion recognized",
            response.status_code == 200,
            f"HTTP {response.status_code}",
        )

        check(
            "Repeated completion preserves profile",
            citizen_ref.get().to_dict() == original_profile,
        )

        check(
            "Repeated completion preserves lock",
            lock_ref.get().to_dict() == original_lock,
        )

        response = client.post(
            "/auth/verify-citizen",
            json=identity,
        )

        check(
            "Existing registration cannot start again",
            response.status_code == 400,
            f"HTTP {response.status_code}",
        )


        check(
            "Repeated completion preserves consumed authorization",
            ticket_ref.get().to_dict() == consumed_record,
        )

        response = client.post(
            "/auth/complete-citizen",
            json=registration,
            headers=forged_headers,
        )

        check(
            "Forged replay rejected",
            response.status_code == 403,
            f"HTTP {response.status_code}",
        )

        check(
            "Forged replay preserves citizen",
            citizen_ref.get().to_dict() == original_profile,
        )

        check(
            "Forged replay preserves registration lock",
            lock_ref.get().to_dict() == original_lock,
        )

        check(
            "No second OTP generated during recovery",
            otp_requests == 1,
        )

        stage = "National ID password login"

        print("\n===== NATIONAL ID LOGIN =====")

        status, wrong = firebase_request(
            "signInWithPassword",
            {
                "email": email,
                "password": "Incorrect!" + uuid.uuid4().hex,
                "returnSecureToken": True,
            },
        )

        check(
            "Incorrect password rejected",
            status == 400,
            f"HTTP {status}",
        )

        status, login = firebase_request(
            "signInWithPassword",
            {
                "email": email,
                "password": password,
                "returnSecureToken": True,
            },
        )

        require(
            "National ID and password login successful",
            status == 200 and "idToken" in login,
            f"HTTP {status}",
        )

        check(
            "Login retained original UID",
            login.get("localId") == uid,
        )

        stage = "Session verification"

        print("\n===== AUTOMATIC ROLE DETECTION =====")

        response = client.get(
            "/auth/session",
            headers=authorization(login["idToken"]),
        )

        require(
            "Trusted session accepted",
            response.status_code == 200,
            f"HTTP {response.status_code}",
        )

        session = response.json()

        check(
            "Citizen role detected automatically",
            session.get("role") == "citizen",
        )

        check(
            "Session UID correct",
            session.get("uid") == uid,
        )

        check(
            "National ID not returned in session",
            national_id not in response.text,
        )

        check(
            "Phone not returned in session",
            phone not in response.text,
        )

        response = client.post(
            "/auth/complete-citizen",
            json=registration,
            headers=authorization(login["idToken"]),
        )

        check(
            "Password-only session cannot replace OTP",
            response.status_code == 403,
            f"HTTP {response.status_code}",
        )

        check(
            "Original registration remains unchanged",
            citizen_ref.get().to_dict() == original_profile,
        )

except Exception as exc:
    if str(exc) != "Required check failed":
        failures.append(stage)

    print("\nFAILED STAGE:", stage)
    print("Exception:", type(exc).__name__)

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
        if uid:
            db.collection("citizens").document(uid).delete()

            check(
                "Temporary citizen profile removed",
                not db.collection("citizens")
                .document(uid).get().exists,
            )

        if ticket_ref is not None:
            ticket_ref.delete()

            check(
                "Temporary authorization removed",
                not ticket_ref.get().exists,
            )

        lock_ref.delete()

        check(
            "Temporary registration lock removed",
            not lock_ref.get().exists,
        )

    except Exception as exc:
        failures.append("Firestore cleanup")
        print("Firestore cleanup error:", type(exc).__name__)

    if uid:
        try:
            auth.delete_user(uid)

            try:
                auth.get_user(uid)
                deleted = False
            except auth.UserNotFoundError:
                deleted = True

            check("Temporary Firebase account removed", deleted)

        except Exception as exc:
            failures.append("Auth cleanup")
            print("Auth cleanup error:", type(exc).__name__)

    client.close()

print("\n===== FINAL REGISTRATION FLOW RESULTS =====")
print("Total OTP requests:", otp_requests)
print("Passed:", passed)
print("Failed:", len(failures))

if failures:
    for failure in failures:
        print("FAILED |", failure)

    print("W5-Z08E.4D REGISTRATION FLOW FAILED")
    sys.exit(1)

print("W5-Z08E.4D REGISTRATION FLOW PASSED")
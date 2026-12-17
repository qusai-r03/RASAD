"""Trusted RASD session verification for existing Firebase accounts."""

import re

from fastapi import APIRouter, Header, HTTPException, Response
from firebase_admin import auth, firestore


router = APIRouter(
    prefix="/auth",
    tags=["Authentication"],
)


def unauthorized():
    return HTTPException(
        status_code=401,
        detail="Authentication required.",
        headers={"WWW-Authenticate": "Bearer"},
    )


def forbidden():
    return HTTPException(
        status_code=403,
        detail="Account access unavailable.",
    )


def verify_session_token(authorization):
    if not isinstance(authorization, str):
        raise unauthorized()

    parts = authorization.split()

    if len(parts) != 2 or parts[0].lower() != "bearer":
        raise unauthorized()

    token = parts[1]

    try:
        decoded = auth.verify_id_token(
            token,
            check_revoked=True,
        )
    except (
        auth.InvalidIdTokenError,
        auth.RevokedIdTokenError,
        auth.UserDisabledError,
        auth.UserNotFoundError,
        ValueError,
    ):
        raise unauthorized() from None
    except Exception:
        raise HTTPException(
            status_code=503,
            detail="Authentication service unavailable.",
        ) from None

    if not isinstance(decoded, dict):
        raise unauthorized()

    uid = decoded.get("uid")
    email = decoded.get("email")

    if (
        not isinstance(uid, str)
        or not uid
        or "/" in uid
        or not isinstance(email, str)
    ):
        raise unauthorized()

    match = re.fullmatch(
        r"([0-9]{10})@rasd\.invalid",
        email,
    )

    if match is None:
        raise unauthorized()

    return uid, match.group(1)


def resolve_account_role(
    national_id,
    citizen,
    employee,
):
    """Require exactly one matching trusted account profile."""

    if (
        not isinstance(national_id, str)
        or re.fullmatch(r"[0-9]{10}", national_id) is None
    ):
        raise forbidden()

    if (citizen is None) == (employee is None):
        raise forbidden()

    if citizen is not None:
        profile = citizen
        expected_role = "citizen"
    else:
        profile = employee
        expected_role = "employee"

    if not isinstance(profile, dict):
        raise forbidden()

    if profile.get("role") != expected_role:
        raise forbidden()

    if profile.get("nationalId") != national_id:
        raise forbidden()

    # Preserve the existing account-access requirement.
    if profile.get("accountStatus") != "active":
        raise forbidden()

    return expected_role


def load_account_profiles(uid):
    db = firestore.client()

    citizen_ref = db.collection("citizens").document(uid)
    employee_ref = db.collection("employees").document(uid)

    transaction = db.transaction(read_only=True)

    @firestore.transactional
    def read_profiles(transaction):
        requested_fields = [
            "nationalId",
            "role",
            "accountStatus",
        ]

        citizen = citizen_ref.get(
            transaction=transaction,
            field_paths=requested_fields,
        )

        employee = employee_ref.get(
            transaction=transaction,
            field_paths=requested_fields,
        )

        return (
            citizen.to_dict() if citizen.exists else None,
            employee.to_dict() if employee.exists else None,
        )

    return read_profiles(transaction)


@router.get("/session")
def get_session(
    response: Response,
    authorization: str | None = Header(default=None),
):
    uid, national_id = verify_session_token(authorization)

    try:
        citizen, employee = load_account_profiles(uid)
    except Exception:
        raise HTTPException(
            status_code=503,
            detail="Account service unavailable.",
        ) from None

    role = resolve_account_role(
        national_id,
        citizen,
        employee,
    )

    response.headers["Cache-Control"] = "no-store"

    return {
        "success": True,
        "uid": uid,
        "role": role,
    }

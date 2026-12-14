import re
from dataclasses import dataclass

from fastapi import HTTPException
from firebase_admin import auth


CITY_ID_PATTERN = re.compile(
    r"^[a-z0-9]+([_-][a-z0-9]+)*$"
)


@dataclass(frozen=True)
class EmployeeIdentity:
    uid: str
    city_id: str


def is_valid_city_id(value):
    return (
        isinstance(value, str)
        and CITY_ID_PATTERN.fullmatch(value) is not None
    )


def verify_employee_token(token):
    if not isinstance(token, str) or not token.strip():
        raise HTTPException(
            status_code=401,
            detail="Missing Firebase token",
        )

    try:
        decoded = auth.verify_id_token(
            token,
            check_revoked=True,
        )

        uid = decoded["uid"]

        if not isinstance(uid, str) or not uid:
            raise ValueError("Invalid UID")

        return uid

    except Exception as exc:
        raise HTTPException(
            status_code=401,
            detail="Invalid or revoked Firebase token",
        ) from exc


def validate_employee_profile(uid, profile):
    if not isinstance(profile, dict):
        raise HTTPException(
            status_code=403,
            detail="Employee account not found",
        )

    if profile.get("role") != "employee":
        raise HTTPException(
            status_code=403,
            detail="Employee role required",
        )

    if profile.get("accountStatus") != "active":
        raise HTTPException(
            status_code=403,
            detail="Employee account is not active",
        )

    city_id = profile.get("cityId")

    if not is_valid_city_id(city_id):
        raise HTTPException(
            status_code=403,
            detail="Employee has no valid city assignment",
        )

    return EmployeeIdentity(
        uid=uid,
        city_id=city_id,
    )


def authorize_report_access(employee, report):
    if not isinstance(report, dict):
        raise HTTPException(
            status_code=404,
            detail="Report not found",
        )

    report_city = report.get("cityId")

    if (
        not is_valid_city_id(report_city)
        or report_city != employee.city_id
    ):
        raise HTTPException(
            status_code=403,
            detail="Report is outside the assigned city",
        )

    return report


def load_authorized_employee(db, uid, transaction=None):
    reference = db.collection("employees").document(uid)

    if transaction is None:
        snapshot = reference.get()
    else:
        snapshot = reference.get(transaction=transaction)

    profile = (
        snapshot.to_dict()
        if snapshot.exists
        else None
    )

    return validate_employee_profile(uid, profile)


def load_authorized_report(
    db,
    employee,
    report_id,
    transaction=None,
):
    reference = db.collection("reports").document(report_id)

    if transaction is None:
        snapshot = reference.get()
    else:
        snapshot = reference.get(transaction=transaction)

    report = (
        snapshot.to_dict()
        if snapshot.exists
        else None
    )

    authorize_report_access(employee, report)

    return reference, report

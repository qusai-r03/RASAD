import re
from datetime import date, datetime, timezone
from unicodedata import normalize

import firebase_admin
from firebase_admin import firestore
from google.cloud.firestore_v1.base_query import FieldFilter


def _name(value):
    if not isinstance(value, str) or len(value) > 100:
        return ""
    return " ".join(normalize("NFC", value).casefold().split())


def verify_government_citizen(
    national_id: str, first_name: str, last_name: str, date_of_birth: str
) -> bool:
    if not isinstance(national_id, str) or not re.fullmatch(r"[0-9]{10}", national_id):
        return False
    first, last = _name(first_name), _name(last_name)
    if not first or not last or not isinstance(date_of_birth, str):
        return False
    try:
        dob = date.fromisoformat(date_of_birth)
    except ValueError:
        return False
    if dob.isoformat() != date_of_birth or dob > datetime.now(timezone.utc).date():
        return False

    app = firebase_admin.get_app("government")
    db = firestore.client(app=app)
    records = (
        db.collection("gov_citizens")
        .where(filter=FieldFilter("nationalId", "==", national_id))
        .limit(2)
        .get()
    )
    if len(records) != 1:
        return False
    row = records[0].to_dict()
    return (
        isinstance(row, dict)
        and row.get("nationalId") == national_id
        and _name(row.get("firstName")) == first
        and _name(row.get("lastName")) == last
        and row.get("dateOfBirth") == date_of_birth
    )

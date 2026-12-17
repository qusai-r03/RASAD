"""Read-only recovery of completed citizen registrations."""

from firebase_admin import firestore


def _normalize_name(value):
    if not isinstance(value, str):
        return None

    normalized = " ".join(value.split())

    return normalized if normalized else None


def matches_completed_registration(profile, uid, data):
    if not isinstance(profile, dict):
        return False

    if not isinstance(uid, str) or not uid.strip() or "/" in uid:
        return False

    first_name = _normalize_name(profile.get("firstName"))
    last_name = _normalize_name(profile.get("lastName"))

    if first_name is None or last_name is None:
        return False

    return (
        profile.get("uid") == uid
        and profile.get("role") == "citizen"
        and profile.get("accountStatus") == "active"
        and profile.get("identityVerificationStatus") == "verified"
        and profile.get("phoneVerified") is True
        and profile.get("nationalId") == data.nationalId
        and profile.get("phoneNumber") == data.phoneNumber
        and profile.get("dateOfBirth") == data.dateOfBirth
        and first_name == _normalize_name(data.firstName)
        and last_name == _normalize_name(data.lastName)
        and profile.get("createdAt") is not None
    )


def _check_completed_registration(transaction, db, uid, data):
    citizen_ref = db.collection("citizens").document(uid)
    employee_ref = db.collection("employees").document(uid)

    citizen_snapshot = citizen_ref.get(transaction=transaction)
    employee_snapshot = employee_ref.get(transaction=transaction)

    if employee_snapshot.exists:
        return False

    if not citizen_snapshot.exists:
        return False

    return matches_completed_registration(
        citizen_snapshot.to_dict(),
        uid,
        data,
    )


def registration_already_completed(db, uid, data):
    if not isinstance(uid, str) or not uid.strip() or "/" in uid:
        return False

    transaction = db.transaction(read_only=True)

    @firestore.transactional
    def inspect(transaction):
        return _check_completed_registration(
            transaction,
            db,
            uid,
            data,
        )

    return inspect(transaction)

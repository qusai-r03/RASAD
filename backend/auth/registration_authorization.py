"""Short-lived, identity-bound registration authorizations."""

import hashlib
import hmac
import json
import re
import secrets

from datetime import datetime, timedelta, timezone


AUTHORIZATION_LIFETIME = timedelta(minutes=5)

AUTHORIZATION_COLLECTION = "_registrationLocks"

TOKEN_PATTERN = re.compile(r"^[A-Za-z0-9_-]{43}$")


class InvalidRegistrationAuthorization(Exception):
    """The registration authorization cannot be accepted."""


def utc_now():
    return datetime.now(timezone.utc)


def _validate_uid(uid):
    if (
        not isinstance(uid, str)
        or not uid.strip()
        or len(uid) > 128
        or "/" in uid
    ):
        raise InvalidRegistrationAuthorization()


def _validate_token(token):
    if not isinstance(token, str):
        raise InvalidRegistrationAuthorization()

    if TOKEN_PATTERN.fullmatch(token) is None:
        raise InvalidRegistrationAuthorization()


def _normalized_name(value):
    if not isinstance(value, str):
        raise InvalidRegistrationAuthorization()

    normalized = " ".join(value.split())

    if not normalized:
        raise InvalidRegistrationAuthorization()

    return normalized


def _binding(uid, data):
    _validate_uid(uid)

    payload = {
        "purpose": "citizen-registration-v1",
        "uid": uid,
        "nationalId": data.nationalId,
        "firstName": _normalized_name(data.firstName),
        "lastName": _normalized_name(data.lastName),
        "dateOfBirth": data.dateOfBirth,
        "phoneNumber": data.phoneNumber,
    }

    return json.dumps(
        payload,
        sort_keys=True,
        separators=(",", ":"),
        ensure_ascii=False,
    ).encode("utf-8")


def _digest(token, uid, data):
    _validate_token(token)

    return hmac.new(
        token.encode("ascii"),
        _binding(uid, data),
        hashlib.sha256,
    ).hexdigest()


def authorization_document_id(uid):
    _validate_uid(uid)

    hashed_uid = hashlib.sha256(
        ("rasd-registration-v1:" + uid).encode("utf-8")
    ).hexdigest()

    return "pending-" + hashed_uid


def authorization_reference(db, uid):
    return db.collection(
        AUTHORIZATION_COLLECTION
    ).document(
        authorization_document_id(uid)
    )


def create_authorization(uid, data, *, now=None):
    _validate_uid(uid)

    issued_at = now if now is not None else utc_now()

    if (
        not isinstance(issued_at, datetime)
        or issued_at.tzinfo is None
    ):
        raise InvalidRegistrationAuthorization()

    token = secrets.token_urlsafe(32)

    record = {
        "version": 1,
        "purpose": "citizen-registration",
        "digest": _digest(token, uid, data),
        "issuedAt": issued_at,
        "expiresAt": issued_at + AUTHORIZATION_LIFETIME,
        "consumed": False,
    }

    return token, record


def validate_authorization(
    record,
    token,
    uid,
    data,
    *,
    now=None,
):
    _validate_token(token)
    _validate_uid(uid)

    if not isinstance(record, dict):
        raise InvalidRegistrationAuthorization()

    if type(record.get("version")) is not int:
        raise InvalidRegistrationAuthorization()

    if record.get("version") != 1:
        raise InvalidRegistrationAuthorization()

    if record.get("purpose") != "citizen-registration":
        raise InvalidRegistrationAuthorization()

    if record.get("consumed") is not False:
        raise InvalidRegistrationAuthorization()

    issued_at = record.get("issuedAt")
    expires_at = record.get("expiresAt")
    current = now if now is not None else utc_now()

    for timestamp in (issued_at, expires_at, current):
        if (
            not isinstance(timestamp, datetime)
            or timestamp.tzinfo is None
        ):
            raise InvalidRegistrationAuthorization()

    if issued_at > current:
        raise InvalidRegistrationAuthorization()

    if expires_at <= current:
        raise InvalidRegistrationAuthorization()

    if expires_at <= issued_at:
        raise InvalidRegistrationAuthorization()

    if expires_at - issued_at > AUTHORIZATION_LIFETIME:
        raise InvalidRegistrationAuthorization()

    stored_digest = record.get("digest")

    if (
        not isinstance(stored_digest, str)
        or re.fullmatch(r"[0-9a-f]{64}", stored_digest) is None
    ):
        raise InvalidRegistrationAuthorization()

    expected = _digest(token, uid, data)

    if not hmac.compare_digest(stored_digest, expected):
        raise InvalidRegistrationAuthorization()

    return True


class CompletedAuthorization(Exception):
    """A valid authorization was already consumed."""


def read_authorization(transaction, db, token, uid, data):
    reference = authorization_reference(db, uid)

    snapshot = reference.get(transaction=transaction)

    if not snapshot.exists:
        raise InvalidRegistrationAuthorization()

    record = snapshot.to_dict()

    if not isinstance(record, dict):
        raise InvalidRegistrationAuthorization()

    if record.get("consumed") is True:
        # Recheck the original binding and expiry without permitting
        # another write or another registration.
        original = dict(record)
        original["consumed"] = False

        validate_authorization(
            original,
            token,
            uid,
            data,
        )

        raise CompletedAuthorization()

    validate_authorization(
        record,
        token,
        uid,
        data,
    )

    return reference


def consume_authorization(transaction, reference):
    # Must be called inside the same transaction that creates
    # the citizen profile, following read_authorization.
    transaction.update(
        reference,
        {"consumed": True},
    )

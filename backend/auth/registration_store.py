"""Transactional citizen profile registration."""

import random
import time

from firebase_admin import firestore

from backend.auth.registration_recovery import (
    _check_completed_registration,
)

from backend.auth.registration_authorization import (
    CompletedAuthorization,
    InvalidRegistrationAuthorization,
    read_authorization,
    consume_authorization,
)

from google.api_core.exceptions import Aborted
from google.cloud.firestore_v1.base_query import FieldFilter


class RegistrationConflict(Exception):
    """Registration conflicts with an existing account."""


def phone_variants(phone: str) -> tuple[str, ...]:
    """Include common legacy Jordanian phone formats."""

    variants = [phone, phone.removeprefix("+")]

    if phone.startswith("+962") and len(phone) == 13:
        variants.append("0" + phone[4:])
        variants.append("00962" + phone[4:])

    return tuple(dict.fromkeys(variants))


def _has_match(collection, field, values, transaction):
    operator = "==" if len(values) == 1 else "in"
    value = values[0] if len(values) == 1 else list(values)

    query = (
        collection
        .where(filter=FieldFilter(field, operator, value))
        .limit(1)
    )

    return bool(list(query.stream(transaction=transaction)))


def _write_citizen(transaction, db, uid, data):
    """Perform all uniqueness checks before any writes."""

    citizens = db.collection("citizens")
    employees = db.collection("employees")

    citizen_ref = citizens.document(uid)
    employee_ref = employees.document(uid)

    lock_ref = (
        db.collection("_registrationLocks")
        .document("citizenRegistration")
    )

    # A common transaction dependency serializes registrations.
    # This document contains no identity or phone information.
    lock_snapshot = lock_ref.get(transaction=transaction)

    if citizen_ref.get(transaction=transaction).exists:
        raise RegistrationConflict()

    if employee_ref.get(transaction=transaction).exists:
        raise RegistrationConflict()

    phones = phone_variants(data.phoneNumber)

    for collection in (citizens, employees):
        if _has_match(
            collection,
            "nationalId",
            (data.nationalId,),
            transaction,
        ):
            raise RegistrationConflict()

        if _has_match(
            collection,
            "phoneNumber",
            phones,
            transaction,
        ):
            raise RegistrationConflict()

    citizen_data = {
        "uid": uid,
        "nationalId": data.nationalId,
        "firstName": data.firstName.strip(),
        "lastName": data.lastName.strip(),
        "dateOfBirth": data.dateOfBirth,
        "phoneNumber": data.phoneNumber,
        "phoneVerified": True,
        "role": "citizen",
        "accountStatus": "active",
        "identityVerificationStatus": "verified",
        "createdAt": firestore.SERVER_TIMESTAMP,
    }

    revision = 0

    if lock_snapshot.exists:
        revision = lock_snapshot.to_dict().get("revision", 0)

        if type(revision) is not int or revision < 0:
            raise RuntimeError("Invalid registration lock")

    transaction.set(
        lock_ref,
        {
            "revision": revision + 1,
            "updatedAt": firestore.SERVER_TIMESTAMP,
        },
    )

    # Creation precondition prevents accidental overwrites.
    transaction.create(citizen_ref, citizen_data)


MAX_REGISTRATION_ATTEMPTS = 6
INITIAL_RETRY_DELAY = 0.25
MAX_RETRY_DELAY = 4.0


def _transaction_aborted(error):
    """Only recognize explicit Firestore transaction aborts."""

    seen = set()
    current = error

    while current is not None and id(current) not in seen:
        seen.add(id(current))

        if isinstance(current, Aborted):
            return True

        if not isinstance(current, ValueError):
            return False

        current = current.__cause__

    return False


def register_citizen(db, uid, data, *, registration_token=None):
    if not isinstance(uid, str) or not uid.strip() or "/" in uid:
        raise ValueError("Invalid authenticated UID")

    for attempt in range(MAX_REGISTRATION_ATTEMPTS):
        transaction = db.transaction(max_attempts=1)

        @firestore.transactional
        def save(transaction):
            authorization_ref = None

            if registration_token is not None:
                try:
                    authorization_ref = read_authorization(
                        transaction,
                        db,
                        registration_token,
                        uid,
                        data,
                    )
                except CompletedAuthorization:
                    if not _check_completed_registration(
                        transaction,
                        db,
                        uid,
                        data,
                    ):
                        raise InvalidRegistrationAuthorization() from None

                    # Matching completed registration, no writes.
                    return

            _write_citizen(transaction, db, uid, data)

            if authorization_ref is not None:
                consume_authorization(
                    transaction,
                    authorization_ref,
                )

        try:
            save(transaction)
            return

        except RegistrationConflict:
            raise

        except (Aborted, ValueError) as exc:
            if not _transaction_aborted(exc):
                raise

            if attempt + 1 >= MAX_REGISTRATION_ATTEMPTS:
                raise

            ceiling = min(
                MAX_RETRY_DELAY,
                INITIAL_RETRY_DELAY * (2 ** attempt),
            )

            delay = random.uniform(
                ceiling * 0.25,
                ceiling,
            )

            time.sleep(delay)

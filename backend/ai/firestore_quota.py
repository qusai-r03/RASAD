"""Durable quota candidate for server-only AI requests.

Not enabled in production.
All workers must share the same quota document.
"""

import hashlib
import math
import re
import secrets
import time

from google.cloud import firestore


COLLECTION = "aiQuota"
DOCUMENT = "global"

MINUTE_LIMIT = 3
DAY_LIMIT = 20
ACCOUNT_COOLDOWN = 30
LEASE_SECONDS = 120

HASH = re.compile(r"[a-f0-9]{64}")


class QuotaDenied(RuntimeError):
    def __init__(self, retry_after):
        super().__init__("AI quota reached")
        self.retry_after = max(
            1, math.ceil(retry_after)
        )


class InvalidQuotaState(RuntimeError):
    """Quota data is invalid; fail closed."""


def digest(value):
    if (
        not isinstance(value, str)
        or not value
    ):
        raise ValueError("Invalid identifier")

    return hashlib.sha256(
        value.encode("utf-8")
    ).hexdigest()


def valid_time(value):
    return (
        type(value) in (int, float)
        and math.isfinite(value)
        and value >= 0
    )


def valid_hash(value):
    return (
        isinstance(value, str)
        and HASH.fullmatch(value) is not None
    )


def initial_state():
    return {
        "version": 1,
        "calls": [],
        "lease": None,
        "lastObservedAt": 0,
    }


def validate_state(state, now):
    if (
        not isinstance(state, dict)
        or set(state) != {
            "version",
            "calls",
            "lease",
            "lastObservedAt",
        }
        or state["version"] != 1
        or not valid_time(now)
        or not valid_time(state["lastObservedAt"])
        or state["lastObservedAt"] > now
    ):
        raise InvalidQuotaState(
            "Invalid quota state or clock"
        )

    calls = state["calls"]

    if (
        not isinstance(calls, list)
        or len(calls) > DAY_LIMIT
    ):
        raise InvalidQuotaState(
            "Invalid request history"
        )

    previous = 0

    for call in calls:
        if (
            not isinstance(call, dict)
            or set(call) != {"at", "account"}
            or not valid_time(call["at"])
            or not valid_hash(call["account"])
            or call["at"] < previous
            or call["at"] > state["lastObservedAt"]
        ):
            raise InvalidQuotaState(
                "Invalid request history"
            )

        previous = call["at"]

    lease = state["lease"]

    if lease is not None and (
        not isinstance(lease, dict)
        or set(lease) != {"id", "expiresAt"}
        or not valid_hash(lease["id"])
        or not valid_time(lease["expiresAt"])
        or lease["expiresAt"]
            <= state["lastObservedAt"]
        or lease["expiresAt"]
            > state["lastObservedAt"] + LEASE_SECONDS
    ):
        raise InvalidQuotaState(
            "Invalid active lease"
        )


def reservation_state(state, uid, token, now):
    validate_state(state, now)

    account = digest(uid)

    calls = [
        call for call in state["calls"]
        if call["at"] > now - 86400
    ]

    recent = [
        call for call in calls
        if call["at"] > now - 60
    ]

    delays = []

    if len(calls) >= DAY_LIMIT:
        delays.append(
            calls[0]["at"] + 86400 - now
        )

    if len(recent) >= MINUTE_LIMIT:
        delays.append(
            recent[0]["at"] + 60 - now
        )

    for call in calls:
        if call["account"] == account:
            delay = (
                call["at"]
                + ACCOUNT_COOLDOWN
                - now
            )

            if delay > 0:
                delays.append(delay)

    lease = state["lease"]

    if (
        lease is not None
        and lease["expiresAt"] > now
    ):
        delays.append(
            lease["expiresAt"] - now
        )

    if delays:
        raise QuotaDenied(max(delays))

    return {
        "version": 1,
        "calls": [
            *calls,
            {
                "at": now,
                "account": account,
            },
        ],
        "lease": {
            "id": digest(token),
            "expiresAt": now + LEASE_SECONDS,
        },
        "lastObservedAt": now,
    }


def release_state(state, token, now):
    validate_state(state, now)

    lease = state["lease"]

    if (
        lease is None
        or lease["id"] != digest(token)
    ):
        return state, False

    return {
        **state,
        "lease": None,
    }, True


class FirestoreQuota:

    def __init__(self, db, clock=time.time, *, document=DOCUMENT):
        self.db = db
        self.clock = clock

        self.ref = (
            db.collection(COLLECTION)
            .document(document)
        )

    def reserve(self, uid):
        token = secrets.token_urlsafe(32)

        @firestore.transactional
        def commit(transaction):
            snapshot = self.ref.get(
                transaction=transaction
            )

            state = (
                snapshot.to_dict()
                if snapshot.exists
                else initial_state()
            )

            updated = reservation_state(
                state,
                uid,
                token,
                self.clock(),
            )

            transaction.set(
                self.ref, updated
            )

        commit(self.db.transaction())

        return token

    def release(self, token):

        @firestore.transactional
        def commit(transaction):
            snapshot = self.ref.get(
                transaction=transaction
            )

            if not snapshot.exists:
                raise InvalidQuotaState(
                    "Missing quota document"
                )

            updated, released = release_state(
                snapshot.to_dict(),
                token,
                self.clock(),
            )

            if released:
                transaction.set(
                    self.ref, updated
                )

            return released

        return commit(self.db.transaction())

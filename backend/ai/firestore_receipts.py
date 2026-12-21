"""Durable prediction storage for hosted report submission.
The caller must use a Firestore transaction and must finish
authorization and other reads before staging these writes.
"""

import hashlib
import hmac
import re
import secrets
from datetime import datetime, timedelta, timezone

from pydantic import ValidationError

from backend.ai.priority_rules import public_prediction
from backend.ai.receipts import (
    InvalidPredictionReference,
    TTL_SECONDS,
)
from backend.ai.schemas import ModelPrediction


COLLECTION = "aiPredictionReceipts"
MAX_IMAGE_BYTES = 5 * 1024 * 1024

REFERENCE_PATTERN = re.compile(r"[A-Za-z0-9_-]{43}")
DIGEST_PATTERN = re.compile(r"[a-f0-9]{64}")


def utc_now():
    return datetime.now(timezone.utc)


def valid_uid(uid):
    return isinstance(uid, str) and bool(uid.strip())


def image_digest(image):
    if (
        not isinstance(image, bytes)
        or not image
        or len(image) > MAX_IMAGE_BYTES
    ):
        raise InvalidPredictionReference(
            "Invalid image"
        )

    return hashlib.sha256(image).hexdigest()


def reference_digest(reference):
    if (
        not isinstance(reference, str)
        or REFERENCE_PATTERN.fullmatch(reference) is None
    ):
        raise InvalidPredictionReference(
            "Invalid prediction reference"
        )

    return hashlib.sha256(
        reference.encode("ascii")
    ).hexdigest()


class FirestorePredictionReceipts:

    def __init__(self, db, clock=utc_now):
        self.db = db
        self.clock = clock

    def _document(self, reference):
        digest = reference_digest(reference)
        return self.db.collection(COLLECTION).document(digest)

    def issue(self, uid, image, prediction):
        if not valid_uid(uid):
            raise InvalidPredictionReference(
                "Invalid prediction owner"
            )

        digest = image_digest(image)

        validated = ModelPrediction.model_validate(
            prediction.model_dump()
        )

        now = self.clock()
        reference = secrets.token_urlsafe(32)

        self._document(reference).create({
            "citizenId": uid,
            "imageDigest": digest,
            "prediction": validated.model_dump(
                exclude={"explanation"}
            ),
            "createdAt": now,
            "expiresAt": now + timedelta(
                seconds=TTL_SECONDS
            ),
            "usedAt": None,
            "reportId": None,
        })

        return reference

    def stage_report_creation(
        self,
        transaction,
        reference,
        uid,
        image,
        report_ref,
        report_data,
        *, submission_key=None,
    ):
        """Stage report creation and receipt consumption.

        This method does not commit the transaction.
        The caller must implement request idempotency,
        authorization and upload failure handling.
        """

        if not valid_uid(uid):
            raise InvalidPredictionReference(
                "Invalid prediction reference"
            )

        digest = image_digest(image)
        receipt_ref = self._document(reference)

        if (
            report_ref.path != f"reports/{report_ref.id}"
            or report_data.get("reportId") != report_ref.id
            or report_data.get("citizenId") != uid
        ):
            raise InvalidPredictionReference(
                "Invalid report ownership"
            )

        snapshot = receipt_ref.get(
            transaction=transaction
        )

        if not snapshot.exists:
            raise InvalidPredictionReference(
                "Invalid prediction reference"
            )

        receipt = snapshot.to_dict()

        if not isinstance(receipt, dict):
            raise InvalidPredictionReference(
                "Invalid prediction reference"
            )

        expires_at = receipt.get("expiresAt")

        stored_digest = receipt.get("imageDigest")

        now = self.clock()

        if (
            receipt.get("citizenId") != uid
            or "usedAt" not in receipt
            or "reportId" not in receipt
            or receipt.get("usedAt") is not None
            or receipt.get("reportId") is not None
            or not isinstance(expires_at, datetime)
            or expires_at.utcoffset() is None
            or expires_at <= now
            or not isinstance(stored_digest, str)
            or DIGEST_PATTERN.fullmatch(
                stored_digest
            ) is None
            or not hmac.compare_digest(
                stored_digest,
                digest
            )
        ):
            raise InvalidPredictionReference(
                "Invalid prediction reference"
            )

        prediction = receipt.get("prediction")

        if not isinstance(prediction, dict):
            raise InvalidPredictionReference(
                "Invalid prediction reference"
            )

        try:
            validated = ModelPrediction.model_validate({
                **prediction,
                # Explanation is intentionally not stored.
                "explanation": "Not retained",
            })
        except ValidationError:
            raise InvalidPredictionReference(
                "Invalid stored prediction"
            ) from None

        result = public_prediction(validated)

        trusted_fields = {
            "aiPredictedCategory":
                result["aiPredictedCategory"],
            "aiSeverity": result["severity"],
            "aiConfidence":
                result["aiConfidence"],
            "suggestedPriority":
                result["suggestedPriority"],
        }

        transaction.create(
            report_ref,
            {
                **report_data,
                **trusted_fields,
            },
        )

        transaction.update(
            receipt_ref,
            {
                "usedAt": now,
                "reportId": report_ref.id,
                **({"submissionKey": submission_key} if submission_key else {}),
            },
        )

        return trusted_fields

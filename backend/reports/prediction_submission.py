"""Consume a durable prediction exactly once, including retries after a lost response."""
import hashlib
import json
from datetime import datetime, timezone

from firebase_admin import firestore
from fastapi import HTTPException

from backend.ai.firestore_receipts import FirestorePredictionReceipts, image_digest
from backend.ai.receipts import InvalidPredictionReference


def submission_key(uid, image, category, description, latitude, longitude):
    payload = [uid, image_digest(image), category, description, latitude, longitude]
    return hashlib.sha256(json.dumps(payload, allow_nan=False).encode()).hexdigest()


def response_for(data):
    return {
        "success": True,
        **{key: data.get(key) for key in (
            "reportId", "imageUrl", "cityId", "cityName", "areaId", "areaName"
        )},
        "message": "Report submitted successfully",
    }


class PredictionSubmission:
    def __init__(self, db, reference, uid, image, key):
        self.db, self.uid, self.image, self.key = db, uid, image, key
        self.store = FirestorePredictionReceipts(db)
        self.reference = reference
        self.receipt = self.store._document(reference)

    def prior_result(self, tx=None):
        data = self.receipt.get(transaction=tx).to_dict()
        if (not data or data.get("citizenId") != self.uid
                or data.get("imageDigest") != image_digest(self.image)):
            raise InvalidPredictionReference()
        if data.get("usedAt") is not None:
            if data.get("submissionKey") != self.key or not data.get("reportId"):
                raise InvalidPredictionReference()
            doc = self.db.collection("reports").document(data["reportId"])
            report = doc.get(transaction=tx).to_dict()
            if not report or report.get("citizenId") != self.uid:
                raise InvalidPredictionReference()
            return response_for(report)
        expires = data.get("expiresAt")
        if (data.get("reportId") is not None or not isinstance(expires, datetime)
                or expires.tzinfo is None or expires <= datetime.now(timezone.utc)):
            raise InvalidPredictionReference()
        return None

    def stage(self, tx, report, payload):
        actor = self.db.collection("citizens").document(self.uid).get(transaction=tx).to_dict()
        if not actor or actor.get("role") != "citizen" or actor.get("accountStatus") != "active":
            raise HTTPException(403, "Account unavailable")
        prior = self.prior_result(tx)
        if prior is not None:
            return prior
        self.store.stage_report_creation(
            tx, self.reference, self.uid, self.image, report, payload, submission_key=self.key
        )
        return None

    def save(self, report, payload):
        @firestore.transactional
        def commit(tx):
            return self.stage(tx, report, payload)
        return commit(self.db.transaction())

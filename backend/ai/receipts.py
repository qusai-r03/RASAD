"""Short-lived, process-local prediction references for the emulator preview.

No client-supplied classification fields are trusted. The future report-saving
service must atomically consume a reference alongside successful persistence.
This module provides atomic local single-use consumption, not report persistence.
A durable transaction is still required for production report saving.
"""
import hashlib
import hmac
import secrets
import threading
import time
from dataclasses import dataclass
from typing import Optional

from backend.ai.priority_rules import public_prediction
from backend.ai.schemas import ModelPrediction

TTL_SECONDS = 600
MAX_RECEIPTS = 256


class InvalidPredictionReference(ValueError):
    """Missing, expired, or mismatched prediction reference."""


@dataclass(frozen=True)
class PredictionReceipt:
    uid: str
    image_digest: bytes
    prediction: ModelPrediction
    expires_at: float


class PredictionReceipts:
    """Bounded local registry. References do not survive a process restart."""

    def __init__(self):
        self._lock = threading.Lock()
        self._items = {}

    def _prune(self, now):
        for key, receipt in list(self._items.items()):
            if receipt.expires_at <= now:
                del self._items[key]

    def issue(self, uid: str, image: bytes, prediction: ModelPrediction) -> str:
        now = time.monotonic()
        with self._lock:
            self._prune(now)
            if len(self._items) >= MAX_RECEIPTS:
                oldest = min(self._items, key=lambda key: self._items[key].expires_at)
                del self._items[oldest]
            ref = secrets.token_urlsafe(32)
            self._items[ref] = PredictionReceipt(
                uid, hashlib.sha256(image).digest(),
                prediction.model_copy(deep=True), now + TTL_SECONDS)
            return ref

    def _read(self, ref: str, uid: str, image: bytes, *, consume: bool) -> dict:
        if not isinstance(ref, str) or not 1 <= len(ref) <= 128:
            raise InvalidPredictionReference("Invalid prediction reference")
        now = time.monotonic()
        with self._lock:
            self._prune(now)
            receipt: Optional[PredictionReceipt] = self._items.get(ref)
            if (receipt is None or receipt.uid != uid
                    or not hmac.compare_digest(receipt.image_digest,
                                               hashlib.sha256(image).digest())):
                raise InvalidPredictionReference("Invalid prediction reference")
            result = public_prediction(receipt.prediction)
            if consume:
                del self._items[ref]
            return result

    def resolve(self, ref: str, uid: str, image: bytes) -> dict:
        """Inspect trusted fields; does not reserve or consume the reference."""
        return self._read(ref, uid, image, consume=False)

    def consume(self, ref: str, uid: str, image: bytes) -> dict:
        """Atomically retrieve and invalidate a reference within this process.

        Not atomic with external report persistence. Do not call this before
        a save that may fail unless the integration explicitly handles loss.
        """
        return self._read(ref, uid, image, consume=True)


receipts = PredictionReceipts()

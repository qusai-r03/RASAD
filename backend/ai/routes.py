import io
import logging
import os
import threading
import time
from collections import deque

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import firebase_admin
from firebase_admin import auth, firestore
from PIL import Image, ImageOps
from starlette.concurrency import run_in_threadpool

from backend.ai.gemini_service import (
    AIConfigurationError, AIProviderError, AIProviderQuotaError,
    AIProviderTimeoutError, AIProviderUnavailableError, MAX_IMAGE_BYTES, predict_image,
)
from backend.ai.firestore_quota import (
    FirestoreQuota,
    QuotaDenied,
)
from backend.ai.firestore_receipts import (
    FirestorePredictionReceipts,
)
from backend.ai.priority_rules import public_prediction
from backend.ai.receipts import receipts, TTL_SECONDS
from backend.reports.correction_images import validate_image

log = logging.getLogger(__name__)

router = APIRouter(prefix="/ai", tags=["AI"])
security = HTTPBearer(auto_error=False)
FORMATS = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}
PRODUCTION_PROJECT = "rasd-5896e"


class PreviewQuota:
    """Conservative in-process limits for single-worker development only."""
    def __init__(self):
        self.lock = threading.Lock()
        self.calls = deque()
        self.active = False

    def reserve(self, uid):
        now = time.monotonic()
        with self.lock:
            while self.calls and self.calls[0][0] <= now - 86400:
                self.calls.popleft()
            recent = [t for t, user in self.calls if t > now - 60]
            if len(self.calls) >= 20:
                delay = max(1, int(self.calls[0][0] + 86400 - now + 0.999))
            elif len(recent) >= 3:
                delay = max(1, int(recent[0] + 60 - now + 0.999))
            elif self.active:
                delay = 30
            else:
                delay = max((max(1, int(t + 30 - now + 0.999))
                             for t, user in self.calls if user == uid and t > now - 30), default=0)
            if delay:
                raise HTTPException(429, "AI temporarily busy or quota reached",
                                    headers={"Retry-After": str(delay)})
            self.calls.append((now, uid))
            self.active = True

    def release(self):
        with self.lock:
            self.active = False


quota = PreviewQuota()


def resolve_ai_context():
    """Resolve the explicitly enabled environment before any provider call.

    Hosted mode is opt-in, uses the primary app only, and cannot fall back
    to emulator or in-memory state. Registration/deployment is coordinated
    separately with the report submission owner.
    """
    hosted = os.getenv("RASD_ENABLE_HOSTED_AI") == "true"
    preview = os.getenv("RASD_ENABLE_GEMINI_PREVIEW") == "true"
    if hosted:
        if (preview or os.getenv("RASD_AI_DURABLE_PREVIEW") == "true"
                or "FIREBASE_AUTH_EMULATOR_HOST" in os.environ
                or "FIRESTORE_EMULATOR_HOST" in os.environ
                or any(os.getenv(name) not in (None, PRODUCTION_PROJECT)
                       for name in ("GCLOUD_PROJECT", "GOOGLE_CLOUD_PROJECT"))
                or not os.getenv("GEMINI_API_KEY", "").strip()):
            raise HTTPException(503, "AI service unavailable")
        try:
            app = firebase_admin.get_app()
            if app.project_id != PRODUCTION_PROJECT:
                raise ValueError("Unexpected Firebase app")
            db = firestore.client(app=app)
            if db.project != PRODUCTION_PROJECT:
                raise ValueError("Unexpected Firestore project")
        except Exception:
            raise HTTPException(503, "AI service unavailable") from None
        return True, app, db

    if (not preview or os.getenv("GCLOUD_PROJECT") != "demo-rasd"
            or os.getenv("FIREBASE_AUTH_EMULATOR_HOST") != "127.0.0.1:9099"
            or os.getenv("FIRESTORE_EMULATOR_HOST") != "127.0.0.1:8080"):
        raise HTTPException(503, "AI preview disabled")
    return False, None, None


def active_citizen(credentials, app=None, db=None):
    if credentials is None:
        raise HTTPException(401, "Firebase authentication required")
    try:
        options = {"check_revoked": True}
        if app is not None:
            options["app"] = app
        uid = auth.verify_id_token(credentials.credentials, **options)["uid"]
        if not isinstance(uid, str) or not uid:
            raise ValueError("Invalid UID")
    except Exception:
        raise HTTPException(401, "Invalid or revoked Firebase token") from None
    try:
        if db is None:
            db = firestore.client()
        snapshot = db.collection("citizens").document(uid).get()
        profile = snapshot.to_dict() if snapshot.exists else {}
    except Exception:
        raise HTTPException(503, "Account verification unavailable") from None
    if not profile or profile.get("role") != "citizen" or profile.get("accountStatus") != "active":
        raise HTTPException(403, "Active citizen account required")
    return uid


def sanitize_image(data, mime):
    if mime not in FORMATS or validate_image(data) != FORMATS[mime]:
        raise HTTPException(400, "Invalid image or MIME type")
    # Decode and re-encode pixels only: no EXIF/GPS or embedded metadata.
    with Image.open(io.BytesIO(data)) as original:
        oriented = ImageOps.exif_transpose(original)
        oriented.thumbnail((1024, 1024))
        rgb = oriented.convert("RGB")
        clean = Image.new("RGB", rgb.size)
        clean.paste(rgb)
        output = io.BytesIO()
        clean.save(output, format="JPEG", quality=85)
        return output.getvalue()


@router.post("/predict")
async def predict(
    image: UploadFile = File(...),
    credentials: HTTPAuthorizationCredentials | None = Depends(security),
):
    try:
        hosted, app, db = await run_in_threadpool(resolve_ai_context)
        uid = await run_in_threadpool(active_citizen, credentials, app, db)
        mime = image.content_type
        if mime not in FORMATS:
            raise HTTPException(400, "Unsupported image MIME type")
        data = await image.read(MAX_IMAGE_BYTES + 1)
        clean = await run_in_threadpool(sanitize_image, data, mime)
    finally:
        await image.close()
    durable = hosted or os.getenv("RASD_AI_DURABLE_PREVIEW") == "true"

    quota_store = None
    receipt_store = None
    lease = None

    if durable:
        try:
            if db is None:
                db = await run_in_threadpool(firestore.client)

            quota_store = FirestoreQuota(db)

            receipt_store = FirestorePredictionReceipts(
                db
            )

            lease = await run_in_threadpool(
                quota_store.reserve, uid
            )

        except QuotaDenied as exc:
            raise HTTPException(
                429,
                "AI temporarily busy or quota reached",
                headers={
                    "Retry-After": str(exc.retry_after)
                },
            ) from None

        except Exception:
            raise HTTPException(
                503,
                "AI quota service unavailable",
            ) from None

    else:
        quota.reserve(uid)

    try:
        result = await run_in_threadpool(
            predict_image, clean, "image/jpeg"
        )

        if durable:
            try:
                prediction_id = await run_in_threadpool(
                    receipt_store.issue,
                    uid,
                    data,
                    result,
                )

            except Exception:
                raise HTTPException(
                    503,
                    "Prediction storage unavailable",
                ) from None

        else:
            prediction_id = receipts.issue(
                uid, data, result
            )

        return {
            **public_prediction(result),
            "predictionId": prediction_id,
            "predictionExpiresIn": TTL_SECONDS,
        }
    except AIConfigurationError:
        raise HTTPException(503, "AI provider unavailable") from None
    except AIProviderQuotaError:
        raise HTTPException(429, "AI provider quota reached") from None
    except AIProviderTimeoutError:
        raise HTTPException(504, "AI prediction timed out") from None
    except AIProviderUnavailableError:
        raise HTTPException(503, "AI provider temporarily unavailable") from None
    except AIProviderError:
        raise HTTPException(502, "AI prediction unavailable") from None
    finally:
        if durable:
            try:
                released = await run_in_threadpool(
                    quota_store.release,
                    lease,
                )

                if not released:
                    log.warning(
                        "AI reservation lease no longer owned"
                    )

            except Exception as exc:
                log.warning(
                    "AI lease release failed: type=%s",
                    type(exc).__name__,
                )

        else:
            quota.release()

import io
import os
import threading
import time
from collections import deque

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin import auth, firestore
from PIL import Image, ImageOps
from starlette.concurrency import run_in_threadpool

from backend.ai.gemini_service import (
    AIConfigurationError, AIProviderError, AIProviderQuotaError,
    AIProviderTimeoutError, AIProviderUnavailableError, MAX_IMAGE_BYTES, predict_image,
)
from backend.ai.priority_rules import public_prediction
from backend.ai.receipts import receipts, TTL_SECONDS
from backend.reports.correction_images import validate_image

router = APIRouter(prefix="/ai", tags=["AI"])
security = HTTPBearer(auto_error=False)
FORMATS = {"image/jpeg": "jpg", "image/png": "png", "image/webp": "webp"}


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


def active_citizen(credentials):
    if credentials is None:
        raise HTTPException(401, "Firebase authentication required")
    try:
        uid = auth.verify_id_token(credentials.credentials, check_revoked=True)["uid"]
        if not isinstance(uid, str) or not uid:
            raise ValueError("Invalid UID")
    except Exception:
        raise HTTPException(401, "Invalid or revoked Firebase token") from None
    try:
        snapshot = firestore.client().collection("citizens").document(uid).get()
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
        # Only the explicitly enabled demo emulator may call an external provider.
        if (os.getenv("RASD_ENABLE_GEMINI_PREVIEW") != "true"
                or os.getenv("GCLOUD_PROJECT") != "demo-rasd"
                or os.getenv("FIREBASE_AUTH_EMULATOR_HOST") != "127.0.0.1:9099"
                or os.getenv("FIRESTORE_EMULATOR_HOST") != "127.0.0.1:8080"):
            raise HTTPException(503, "AI preview disabled")
        uid = await run_in_threadpool(active_citizen, credentials)
        mime = image.content_type
        if mime not in FORMATS:
            raise HTTPException(400, "Unsupported image MIME type")
        data = await image.read(MAX_IMAGE_BYTES + 1)
        clean = await run_in_threadpool(sanitize_image, data, mime)
    finally:
        await image.close()
    quota.reserve(uid)
    try:
        result = await run_in_threadpool(predict_image, clean, "image/jpeg")
        return {**public_prediction(result),
                "predictionId": receipts.issue(uid, data, result),
                "predictionExpiresIn": TTL_SECONDS}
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
        quota.release()

import io
import logging
import os
import time
import warnings

import cloudinary
import cloudinary.uploader
import cloudinary.utils
from fastapi import HTTPException
from PIL import Image

MAX_BYTES = 5 * 1024 * 1024
FORMATS = {"JPEG": "jpg", "PNG": "png", "WEBP": "webp"}
MAX_PIXELS = 20_000_000
log = logging.getLogger(__name__)


def validate_image(data):
    if not data or len(data) > MAX_BYTES:
        raise HTTPException(400, "Image must contain 1 byte to 5 MB")
    try:
        with warnings.catch_warnings():
            warnings.simplefilter("error", Image.DecompressionBombWarning)
            with Image.open(io.BytesIO(data)) as img:
                if img.format not in FORMATS or img.width * img.height > MAX_PIXELS or getattr(img, "n_frames", 1) != 1:
                    raise ValueError("Unsupported image")
                fmt = FORMATS[img.format]
                img.verify()
            with Image.open(io.BytesIO(data)) as img:
                img.load()
        return fmt
    except Exception as exc:
        raise HTTPException(400, "Invalid JPEG, PNG or WebP image") from exc


def configure():
    keys = ("CLOUDINARY_CLOUD_NAME", "CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET")
    if not all(os.getenv(key) for key in keys):
        raise HTTPException(503, "Image storage unavailable")
    cloudinary.config(cloud_name=os.environ[keys[0]], api_key=os.environ[keys[1]], api_secret=os.environ[keys[2]], secure=True)


def upload_image(data, public_id, fmt):
    configure()
    try:
        result = cloudinary.uploader.upload(data, public_id=public_id, type="authenticated", resource_type="image", overwrite=False, format=fmt)
        if result.get("public_id") != public_id or result.get("type") != "authenticated" or result.get("format") != fmt:
            raise ValueError("Unexpected storage metadata")
    except Exception as exc:
        raise HTTPException(502, "Image upload failed") from exc


def delete_image(public_id):
    try:
        configure()
        result = cloudinary.uploader.destroy(public_id, type="authenticated", resource_type="image", invalidate=True)
        if result.get("result") not in ("ok", "not found"):
            raise RuntimeError("Cleanup unsuccessful")
    except Exception:
        log.error("Correction image cleanup failed: %s", public_id)


def signed_image_url(public_id, fmt):
    configure()
    return cloudinary.utils.private_download_url(public_id, fmt, resource_type="image", type="authenticated", expires_at=int(time.time()) + 300, attachment=False)

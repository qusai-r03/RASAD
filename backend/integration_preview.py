"""Local integration app: no production Firebase, Cloudinary or LocationIQ calls.

Run only with the demo Auth and Firestore emulators. The report route is
the same as production; only geography fixture and image storage are substituted.
"""
import os
import hashlib
import hmac
import re
import secrets
import time
from contextlib import asynccontextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import firebase_admin
from fastapi import FastAPI, HTTPException
from fastapi.responses import FileResponse
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from firebase_admin import firestore
from google.auth.credentials import AnonymousCredentials
from firebase_admin import credentials

from backend.geography.service import GeographicAssignmentService
from backend.ai.routes import router as ai_router
from backend.auth.session import router as session_router
from backend.reports.routes import router
from backend.reports.shared_map import router as shared_map_router
from backend.reports.correction_routes import router as correction_router
from backend.reports.employee_routes import router as employee_router
from backend.reports.employee_edit_routes import router as employee_edit_router
from backend.reports.correction_decision_routes import router as correction_decision_router
from backend.reports.location_validation_routes import router as location_validation_router

PROJECT = "demo-rasd"
PRIVATE_IMAGE_KEY = secrets.token_bytes(32)


def evidence_signature(report_id, request_id, fmt, expires):
    payload = f"{report_id}/{request_id}/{fmt}/{expires}"
    return hmac.new(
        PRIVATE_IMAGE_KEY,
        payload.encode(),
        hashlib.sha256,
    ).hexdigest()
FIXTURE = Path(__file__).parent / "geography" / "demo_boundaries.geojson"


class EmulatorCredential(credentials.Base):
    def get_credential(self):
        return AnonymousCredentials()


def require_local_emulators():
    for key, expected in {
        "FIREBASE_AUTH_EMULATOR_HOST": "127.0.0.1:9099",
        "FIRESTORE_EMULATOR_HOST": "127.0.0.1:8080",
        "GCLOUD_PROJECT": PROJECT,
    }.items():
        if os.environ.get(key) != expected:
            raise RuntimeError(f"{key} must be {expected} for integration preview")


@asynccontextmanager
async def lifespan(app):
    require_local_emulators()
    try:
        existing = firebase_admin.get_app()
    except ValueError:
        existing = None
    if existing is not None:
        raise RuntimeError("Run preview in a fresh backend process")
    fb = firebase_admin.initialize_app(EmulatorCredential(), {"projectId": PROJECT})
    try:
        firestore.client(app=fb).collection("citizens").limit(1).get()
        with TemporaryDirectory(prefix="rasd-demo-images-") as folder:
            root = Path(folder)
            public_root = root / "public-reports"
            public_root.mkdir()
            app.mount(
                "/demo-images",
                StaticFiles(directory=str(public_root)),
                name="demo-images",
            )

            def upload(data, *, public_id, **kwargs):
                # Only generated Firestore document IDs are accepted.
                if not public_id.isalnum():
                    raise ValueError("Invalid demo image ID")
                if data.startswith(b"\x89PNG\r\n\x1a\n"):
                    extension = ".png"
                elif data.startswith(b"\xff\xd8\xff"):
                    extension = ".jpg"
                elif data.startswith(b"RIFF") and data[8:12] == b"WEBP":
                    extension = ".webp"
                else:
                    raise ValueError("Unsupported demo image bytes")
                filename = public_id + extension
                (public_root / filename).write_bytes(data)
                return {"public_id": public_id,
                        "secure_url": f"http://127.0.0.1:8000/demo-images/{filename}"}

            def destroy(public_id, **kwargs):
                if public_id.isalnum():
                    for extension in (".png", ".jpg", ".webp"):
                        (public_root / (public_id + extension)).unlink(missing_ok=True)

            private_root = root / "private-corrections"
            private_root.mkdir()
            app.state.private_evidence_root = private_root

            def private_path(public_id, fmt):
                match = re.fullmatch(
                    r"rasd/corrections/([A-Za-z0-9_-]{1,128})/([A-Za-z0-9]{20})",
                    public_id,
                )
                if match is None or fmt not in ("jpg", "png", "webp"):
                    raise ValueError("Invalid correction image reference")

                report_id, request_id = match.groups()
                return private_root / report_id / (request_id + "." + fmt)

            def upload_private(data, public_id, fmt):
                target = private_path(public_id, fmt)
                target.parent.mkdir(parents=True, exist_ok=True)

                with target.open("xb") as output:
                    output.write(data)

            def delete_private(public_id):
                for fmt in ("jpg", "png", "webp"):
                    private_path(public_id, fmt).unlink(missing_ok=True)

            def sign_private(public_id, fmt):
                target = private_path(public_id, fmt)
                if not target.is_file():
                    raise HTTPException(404, "Image not found")

                report_id, request_id = public_id.split("/")[-2:]
                expires = int(time.time()) + 300
                signature = evidence_signature(
                    report_id, request_id, fmt, expires
                )

                return (
                    f"http://127.0.0.1:8000/private-evidence/"
                    f"{report_id}/{request_id}/{fmt}"
                    f"?expires={expires}&signature={signature}"
                )

            # Keep production implementation intact. Substitutes only in
            # this dedicated local process, not in backend.main.
            with patch("backend.reports.routes.get_geographic_service",
                       side_effect=lambda: GeographicAssignmentService(FIXTURE)), \
                 patch("backend.reports.routes.cloudinary.config"), \
                 patch("backend.reports.routes.cloudinary.uploader.upload", side_effect=upload), \
                 patch("backend.reports.routes.cloudinary.uploader.destroy", side_effect=destroy), \
                 patch("backend.reports.correction_service.upload_image", side_effect=upload_private), \
                 patch("backend.reports.correction_service.delete_image", side_effect=delete_private), \
                 patch("backend.reports.correction_service.signed_image_url", side_effect=sign_private), \
                 patch("backend.reports.location_validation.get_geographic_service",
                       side_effect=lambda: GeographicAssignmentService(FIXTURE)), \
                 patch.dict(os.environ, {"CLOUDINARY_CLOUD_NAME": "demo",
                                         "CLOUDINARY_API_KEY": "demo",
                                         "CLOUDINARY_API_SECRET": "demo"}):
                yield
    finally:
        firebase_admin.delete_app(fb)


app = FastAPI(title="RASD local integration only", lifespan=lifespan)
app.add_middleware(CORSMiddleware, allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
                   allow_methods=["GET", "POST", "PATCH"], allow_headers=["Authorization", "Content-Type"])
app.include_router(router)
app.include_router(shared_map_router)
app.include_router(ai_router)
app.include_router(session_router)
app.include_router(correction_router)
app.include_router(employee_router)
app.include_router(employee_edit_router)
app.include_router(correction_decision_router)
app.include_router(location_validation_router)


@app.get("/health")
def health():
    require_local_emulators()
    return {"status": "ok", "project": PROJECT, "mode": "local-integration",
            "geography": "synthetic-polygons", "images": "temporary-local"}


@app.get("/private-evidence/{report_id}/{request_id}/{fmt}")
def private_evidence(
    report_id: str,
    request_id: str,
    fmt: str,
    expires: int,
    signature: str,
):
    require_local_emulators()

    if (
        not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", report_id)
        or not re.fullmatch(r"[A-Za-z0-9]{20}", request_id)
        or fmt not in ("jpg", "png", "webp")
    ):
        raise HTTPException(404, "Image not found")

    if expires <= time.time():
        raise HTTPException(403, "Image link expired")

    expected = evidence_signature(
        report_id, request_id, fmt, expires
    )

    if not hmac.compare_digest(expected, signature):
        raise HTTPException(403, "Invalid image signature")

    target = (
        app.state.private_evidence_root
        / report_id
        / (request_id + "." + fmt)
    )

    if not target.is_file():
        raise HTTPException(404, "Image not found")

    mime = {
        "jpg": "image/jpeg",
        "png": "image/png",
        "webp": "image/webp",
    }[fmt]

    return FileResponse(
        target,
        media_type=mime,
        headers={
            "Cache-Control": "no-store, private",
            "X-Content-Type-Options": "nosniff",
        },
    )

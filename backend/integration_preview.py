"""Local integration app: no production Firebase, Cloudinary or LocationIQ calls.

Run only with the demo Auth and Firestore emulators. The report route is
the same as production; only geography fixture and image storage are substituted.
"""
import os
from contextlib import asynccontextmanager
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest.mock import patch

import firebase_admin
from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from firebase_admin import firestore
from google.auth.credentials import AnonymousCredentials
from firebase_admin import credentials

from backend.geography.service import GeographicAssignmentService
from backend.reports.routes import router

PROJECT = "demo-rasd"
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
            app.mount("/demo-images", StaticFiles(directory=folder), name="demo-images")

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
                (root / filename).write_bytes(data)
                return {"public_id": public_id,
                        "secure_url": f"http://127.0.0.1:8000/demo-images/{filename}"}

            def destroy(public_id, **kwargs):
                if public_id.isalnum():
                    for extension in (".png", ".jpg", ".webp"):
                        (root / (public_id + extension)).unlink(missing_ok=True)

            # Keep production implementation intact. Substitutes only in
            # this dedicated local process, not in backend.main.
            with patch("backend.reports.routes.get_geographic_service",
                       side_effect=lambda: GeographicAssignmentService(FIXTURE)), \
                 patch("backend.reports.routes.cloudinary.config"), \
                 patch("backend.reports.routes.cloudinary.uploader.upload", side_effect=upload), \
                 patch("backend.reports.routes.cloudinary.uploader.destroy", side_effect=destroy), \
                 patch.dict(os.environ, {"CLOUDINARY_CLOUD_NAME": "demo",
                                         "CLOUDINARY_API_KEY": "demo",
                                         "CLOUDINARY_API_SECRET": "demo"}):
                yield
    finally:
        firebase_admin.delete_app(fb)


app = FastAPI(title="RASD local integration only", lifespan=lifespan)
app.add_middleware(CORSMiddleware, allow_origin_regex=r"http://(localhost|127\.0\.0\.1)(:\d+)?",
                   allow_methods=["GET", "POST"], allow_headers=["Authorization", "Content-Type"])
app.include_router(router)


@app.get("/health")
def health():
    require_local_emulators()
    return {"status": "ok", "project": PROJECT, "mode": "local-integration",
            "geography": "synthetic-polygons", "images": "temporary-local"}

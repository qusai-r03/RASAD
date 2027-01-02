
import math
import os
from pathlib import Path

import cloudinary
import cloudinary.uploader

from fastapi import (
    APIRouter,
    Depends,
    File,
    Form,
    HTTPException,
    UploadFile,
)
from fastapi.security import (
    HTTPAuthorizationCredentials,
    HTTPBearer,
)
from firebase_admin import auth, firestore
from google.api_core.exceptions import Forbidden, InvalidArgument, Unauthenticated
from starlette.concurrency import run_in_threadpool

from backend.reports.categories import VALID_CATEGORIES, READABLE_CATEGORIES
from backend.reports.correction_images import validate_image
from backend.reports.prediction_submission import (
    InvalidPredictionReference, PredictionSubmission, response_for, submission_key,
)

from backend.geography.service import (
    AmbiguousLocationError,
    GeographicAssignmentError,
    GeographicAssignmentService,
    LocationIQGeographicAssignmentService,
    GeographicConfigurationError,
    InvalidCoordinatesError,
    UnsupportedLocationError,
)


router = APIRouter(
    prefix="/reports",
    tags=["Reports"],
)

security = HTTPBearer()

MAX_IMAGE_SIZE = 5 * 1024 * 1024

REPORT_CATEGORIES = VALID_CATEGORIES
# Existing manual clients still offer these two report types.
MANUAL_CATEGORIES = READABLE_CATEGORIES

ALLOWED_IMAGE_TYPES = {
    "image/jpeg",
    "image/png",
    "image/webp",
}


def get_geographic_service():
    """
    Use LocationIQ to identify cities and optional GeoJSON
    polygons to identify verified administrative areas.

    If LocationIQ is not configured, preserve the existing
    GeoJSON-only geographic assignment behavior.

    Never guess a city when geographic lookup fails.
    """
    configured_path = os.getenv("RASD_GEOJSON_PATH")
    locationiq_key = os.getenv("LOCATIONIQ_API_KEY")

    if locationiq_key:
        # The bundled demo is synthetic and must not override a live city lookup.
        if configured_path and Path(configured_path).name == "demo_boundaries.geojson":
            configured_path = None
        return LocationIQGeographicAssignmentService(
            geojson_path=(
                Path(configured_path)
                if configured_path
                else None
            ),
            api_key=locationiq_key,
            use_jordan_areas=True,
        )

    if configured_path:
        return GeographicAssignmentService(
            Path(configured_path)
        )

    raise GeographicConfigurationError(
        "Configure LOCATIONIQ_API_KEY or RASD_GEOJSON_PATH"
    )


@router.post("/")
async def create_report(
    category: str = Form(...),
    description: str = Form(""),
    latitude: float = Form(...),
    longitude: float = Form(...),
    image: UploadFile = File(...),
    credentials: HTTPAuthorizationCredentials = Depends(security),
    predictionId: str | None = Form(None, min_length=43, max_length=43),
):
    # 1. Verify Firebase authentication.
    token = credentials.credentials

    try:
        decoded = await run_in_threadpool(
            auth.verify_id_token,
            token,
            check_revoked=True,
        )
        citizen_id = decoded["uid"]

    except Exception as exc:
        raise HTTPException(
            status_code=401,
            detail="Invalid Firebase token",
        ) from exc

    db = firestore.client()

    # 2. Verify active citizen account.
    citizen = (
        db.collection("citizens")
        .document(citizen_id)
        .get()
    )

    citizen_data = (
        citizen.to_dict() if citizen.exists else {}
    )

    if (
        citizen_data.get("role") != "citizen"
        or citizen_data.get("accountStatus") != "active"
    ):
        raise HTTPException(
            status_code=403,
            detail="Only active citizens can submit reports",
        )

    # 3. Validate report information.
    category = category.strip()

    allowed = REPORT_CATEGORIES if predictionId is not None else MANUAL_CATEGORIES
    if category not in allowed:
        raise HTTPException(
            status_code=400,
            detail="Invalid category",
        )

    if len(description) > 2000:
        raise HTTPException(
            status_code=400,
            detail="Description is too long",
        )

    if not (
        math.isfinite(latitude)
        and math.isfinite(longitude)
        and -90 <= latitude <= 90
        and -180 <= longitude <= 180
    ):
        raise HTTPException(
            status_code=400,
            detail="Invalid GPS coordinates",
        )

    # Validate image content before geographic network requests.
    declared_type = image.content_type

    try:
        if declared_type not in ALLOWED_IMAGE_TYPES:
            raise HTTPException(
                status_code=400,
                detail="Only JPEG, PNG and WebP images are allowed",
            )

        image_data = await image.read(MAX_IMAGE_SIZE + 1)

    finally:
        await image.close()

    detected_format = await run_in_threadpool(
        validate_image,
        image_data,
    )

    expected_formats = {
        "image/jpeg": "jpg",
        "image/png": "png",
        "image/webp": "webp",
    }

    if detected_format != expected_formats[declared_type]:
        raise HTTPException(
            status_code=400,
            detail="Detected image format does not match MIME type",
        )

    prediction = None
    if predictionId is not None:
        try:
            prediction = PredictionSubmission(
                db, predictionId, citizen_id, image_data,
                submission_key(citizen_id, image_data, category, description, latitude, longitude),
            )
            prior = await run_in_threadpool(prediction.prior_result)
            if prior is not None:
                return prior
        except InvalidPredictionReference:
            raise HTTPException(409, "Prediction unavailable. Confirm manual submission.") from None
        except Exception:
            raise HTTPException(503, "Prediction check unavailable") from None

    # 4. Identify the city and optional area.
    #
    # Geographic assignment must be performed by the
    # backend using the provided GPS coordinates.
    #
    # Never trust cityId, cityName, areaId, or areaName
    # supplied by the Flutter application.
    try:
        geographic_service = get_geographic_service()

        geographic_assignment = geographic_service.resolve(
            latitude=latitude,
            longitude=longitude,
        )

    except InvalidCoordinatesError as exc:
        raise HTTPException(
            status_code=400,
            detail="Invalid GPS coordinates",
        ) from exc

    except UnsupportedLocationError as exc:
        raise HTTPException(
            status_code=422,
            detail=(exc.public_detail or
                "The selected report location is not "
                "within a supported city"
            ),
        ) from exc

    except AmbiguousLocationError as exc:
        raise HTTPException(
            status_code=422,
            detail=(
                "The selected location cannot be assigned "
                "to a unique city or area"
            ),
        ) from exc

    except GeographicConfigurationError as exc:
        raise HTTPException(
            status_code=503,
            detail=(
                "Geographic assignment is temporarily "
                "unavailable"
            ),
        ) from exc

    except GeographicAssignmentError as exc:
        raise HTTPException(
            status_code=503,
            detail=(
                "Geographic lookup service is "
                "temporarily unavailable"
            ),
        ) from exc

    # 6. Check Cloudinary configuration.
    required_variables = [
        "CLOUDINARY_CLOUD_NAME",
        "CLOUDINARY_API_KEY",
        "CLOUDINARY_API_SECRET",
    ]

    if not all(
        os.getenv(key) for key in required_variables
    ):
        raise HTTPException(
            status_code=503,
            detail="Cloudinary is not configured",
        )

    cloudinary.config(
        cloud_name=os.environ["CLOUDINARY_CLOUD_NAME"],
        api_key=os.environ["CLOUDINARY_API_KEY"],
        api_secret=os.environ["CLOUDINARY_API_SECRET"],
        secure=True,
    )

    # 7. Generate Firestore report ID.
    report_ref = db.collection("reports").document()

    # 8. Upload report image.
    try:
        uploaded = cloudinary.uploader.upload(
            image_data,
            folder="rasd/reports",
            public_id=report_ref.id,
            resource_type="image",
            overwrite=False,
        )

    except Exception as exc:
        raise HTTPException(
            status_code=502,
            detail="Cloudinary image upload failed",
        ) from exc

    # 9. Prepare Firestore report data.
    report_data = {
        "reportId": report_ref.id,
        "citizenId": citizen_id,
        "category": category,
        "citizenSelectedCategory": category,
        "aiPredictedCategory": None,
        "officialCategory": None,
        "reviewStatus": "awaiting_review",
        "description": description,
        "status": "pending",
        "priority": "medium",
        "latitude": latitude,
        "longitude": longitude,
        "createdAt": firestore.SERVER_TIMESTAMP,
        "imageUrl": uploaded["secure_url"],
    }

    # Add geographic fields from the backend resolver.
    #
    # cityId and cityName identify the assigned city.
    # areaId and areaName may be None when the area
    # cannot be identified reliably.
    report_data.update(
        geographic_assignment.to_firestore_fields()
    )

    if prediction is not None:
        # Each attempt owns its own upload. Never remove an image on an
        # ambiguous commit failure, as the transaction may have succeeded.
        def discard_attempt():
            try:
                cloudinary.uploader.destroy(uploaded["public_id"], resource_type="image")
            except Exception:
                pass

        try:
            prior = await run_in_threadpool(prediction.save, report_ref, report_data)
        except InvalidPredictionReference:
            await run_in_threadpool(discard_attempt)
            raise HTTPException(409, "Prediction unavailable. Confirm manual submission.") from None
        except HTTPException:
            await run_in_threadpool(discard_attempt)
            raise
        except Exception:
            raise HTTPException(503, "Retry this submission with the same prediction ID") from None
        if prior is not None:
            if prior["reportId"] != report_ref.id:
                await run_in_threadpool(discard_attempt)
            return prior
        return response_for(report_data)

    # 10. Save report to Firestore.
    try:
        await run_in_threadpool(report_ref.set, report_data)
    except (Forbidden, InvalidArgument, Unauthenticated) as exc:
        # A definitive refusal means this upload is unused.
        try:
            cloudinary.uploader.destroy(
                uploaded["public_id"],
                resource_type="image",
            )
        except Exception:
            pass

        raise HTTPException(
            status_code=500,
            detail="Failed to save report in Firestore",
        ) from exc

    except Exception as exc:
        # A timeout can arrive after Firestore committed. Preserve the image
        # unless the write was definitively refused.
        try:
            snapshot = await run_in_threadpool(report_ref.get)
            saved = snapshot.to_dict() if snapshot.exists else None
        except Exception:
            saved = None
        if (saved and saved.get("citizenId") == citizen_id
                and saved.get("reportId") == report_ref.id
                and saved.get("imageUrl") == uploaded["secure_url"]):
            return response_for(saved)
        raise HTTPException(
            status_code=503,
            detail="Save unconfirmed. Check your reports before resubmitting.",
        ) from exc

    # 11. Return successful report submission.
    return {
        "success": True,
        "reportId": report_ref.id,
        "imageUrl": uploaded["secure_url"],
        "cityId": geographic_assignment.city_id,
        "cityName": geographic_assignment.city_name,
        "areaId": geographic_assignment.area_id,
        "areaName": geographic_assignment.area_name,
        "message": "Report submitted successfully",
    }

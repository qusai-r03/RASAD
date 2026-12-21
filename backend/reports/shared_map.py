"""Authenticated shared map. Never serialize a report document directly."""
from datetime import datetime
import re

from fastapi import APIRouter, Depends, HTTPException, Query, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin import firestore
from google.cloud.firestore_v1.base_query import FieldFilter

from backend.reports.categories import READABLE_CATEGORIES
from backend.reports.employee_authorization import verify_employee_token, validate_employee_profile
from backend.reports.proximity import Point

router = APIRouter(prefix="/reports", tags=["Shared map"])
PAGE_SIZE = 250
FIELDS = ("reviewStatus", "officialCategory", "status", "createdAt", "cityName",
          "latitude", "longitude", "areaName", "officialLatitude",
          "officialLongitude", "officialAreaName")


def label(value):
    return value.strip() if isinstance(value, str) and 0 < len(value.strip()) <= 100 else None


def public_pin(identifier, data):
    if data.get("reviewStatus") != "approved":
        return None
    status = re.sub(r"[\s_-]+", "", str(data.get("status")).lower())
    if status not in ("pending", "inprogress", "resolved"):
        return None
    # Do not publish the original location if a correction is malformed.
    corrected = any(data.get(k) is not None for k in ("officialLatitude", "officialLongitude"))
    try:
        point = Point(data.get("officialLatitude" if corrected else "latitude"),
                      data.get("officialLongitude" if corrected else "longitude"))
    except ValueError:
        return None
    category = label(data.get("officialCategory"))
    created = data.get("createdAt")
    return {
        "reportId": identifier, "reviewStatus": "approved",
        "officialCategory": category if category in READABLE_CATEGORIES else None,
        "status": "in_progress" if status == "inprogress" else status,
        "latitude": point.latitude, "longitude": point.longitude,
        "areaName": label(data.get("officialAreaName" if corrected else "areaName")),
        "cityName": label(data.get("cityName")),
        "date": created.date().isoformat() if isinstance(created, datetime) else None,
    }


def authorize(db, uid):
    citizen = db.collection("citizens").document(uid).get()
    if citizen.exists:
        profile = citizen.to_dict() or {}
        if profile.get("role") == "citizen" and profile.get("accountStatus") == "active":
            return
        raise HTTPException(403, "Inactive or invalid account")
    validate_employee_profile(uid, db.collection("employees").document(uid).get().to_dict())


@router.get("/map")
def shared_map(response: Response, after: str | None = Query(None, min_length=1, max_length=1500),
               credentials: HTTPAuthorizationCredentials = Depends(HTTPBearer())):
    # The shared token helper verifies Firebase signature, revocation and UID.
    uid = verify_employee_token(credentials.credentials)
    if after and ("/" in after or after in (".", "..") or len(after.encode()) > 1500):
        raise HTTPException(400, "Invalid cursor")
    db = firestore.client()
    authorize(db, uid)
    reports = db.collection("reports")
    query = (reports.where(filter=FieldFilter("reviewStatus", "==", "approved"))
             .select(FIELDS).order_by("__name__"))
    if after:
        query = query.start_after({"__name__": reports.document(after)})
    rows = list(query.limit(PAGE_SIZE + 1).stream())
    response.headers["Cache-Control"] = "private, no-store"
    return {"items": [pin for row in rows[:PAGE_SIZE]
                      if (pin := public_pin(row.id, row.to_dict())) is not None],
            "next": rows[PAGE_SIZE - 1].id if len(rows) > PAGE_SIZE else None}

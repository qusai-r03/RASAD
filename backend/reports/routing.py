"""Opt-in Directions proxy. Only the two coordinates reach LocationIQ."""
import json
import os
from urllib.error import HTTPError
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, build_opener

from fastapi import APIRouter, Depends, HTTPException, Response
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin import firestore
from pydantic import BaseModel, ConfigDict, Field

from backend.ai.firestore_quota import FirestoreQuota, QuotaDenied
from backend.reports.employee_authorization import verify_employee_token
from backend.reports.proximity import Point, distance_m
from backend.reports.shared_map import authorize

router = APIRouter(prefix="/reports", tags=["Route check"])
MAX_RESPONSE = 2_000_000
MAX_POINTS = 10000
MAX_DISTANCE = 150_000


class RouteRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    start_latitude: float = Field(strict=True, ge=-90, le=90, allow_inf_nan=False)
    start_longitude: float = Field(strict=True, ge=-180, le=180, allow_inf_nan=False)
    end_latitude: float = Field(strict=True, ge=-90, le=90, allow_inf_nan=False)
    end_longitude: float = Field(strict=True, ge=-180, le=180, allow_inf_nan=False)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def provider_routes(start, end, key):
    coords = ";".join(f"{p.longitude:.6f},{p.latitude:.6f}" for p in (start, end))
    params = urlencode({
        "key": key, "alternatives": "1", "steps": "false",
        "geometries": "geojson", "overview": "full", "radiuses": "100;100",
    })
    url = f"https://us1.locationiq.com/v1/directions/driving/{coords}?{params}"
    try:
        with build_opener(NoRedirect()).open(url, timeout=10) as reply:
            raw = reply.read(MAX_RESPONSE + 1)
        if len(raw) > MAX_RESPONSE:
            raise ValueError("Oversized route")
        return validated_routes(json.loads(raw), start, end)
    except HTTPError as exc:
        if exc.code == 429:
            raise HTTPException(429, "Routing quota reached", headers={"Retry-After": "60"}) from None
        if exc.code in (400, 404):
            raise HTTPException(422, "No route available") from None
        raise HTTPException(502, "Routing provider unavailable") from None
    except Exception:
        # Do not log provider exceptions: the URL contains a secret.
        raise HTTPException(502, "Routing provider unavailable") from None


def validated_routes(payload, start, end):
    if not isinstance(payload, dict) or payload.get("code") != "Ok":
        raise ValueError("No route")
    routes = payload.get("routes")
    if not isinstance(routes, list) or not routes:
        raise ValueError("No route")
    output = []
    for route in routes[:2]:
        geometry = route["geometry"]
        coords = geometry["coordinates"]
        if geometry["type"] != "LineString" or not isinstance(coords, list) or not 2 <= len(coords) <= MAX_POINTS:
            raise ValueError("Invalid geometry")
        if any(not isinstance(p, list) or len(p) != 2 for p in coords):
            raise ValueError("Invalid position")
        points = [Point(p[1], p[0]) for p in coords]
        if (distance_m(start, points[0]) > 200 or distance_m(end, points[-1]) > 200
                or len(set(points)) < 2):
            raise ValueError("Unexpected geometry")
        clean = {"geometry": {"type": "LineString", "coordinates": coords}}
        if clean not in output:
            output.append(clean)
    return {"code": "Ok", "routes": output}


@router.post("/route-check")
def route_check(body: RouteRequest, response: Response,
                credentials: HTTPAuthorizationCredentials = Depends(HTTPBearer())):
    uid = verify_employee_token(credentials.credentials)
    if "/" in uid:
        raise HTTPException(401, "Invalid session")
    if os.getenv("RASD_ENABLE_HOSTED_ROUTING") != "true":
        raise HTTPException(503, "Routing disabled")
    key = os.getenv("LOCATIONIQ_API_KEY", "").strip()
    if not key:
        raise HTTPException(503, "Routing unavailable")
    start = Point(body.start_latitude, body.start_longitude)
    end = Point(body.end_latitude, body.end_longitude)
    if not 1 <= distance_m(start, end) <= MAX_DISTANCE:
        raise HTTPException(422, "Choose distinct nearby endpoints")
    try:
        db = firestore.client()
        authorize(db, uid)
        # Dedicated server-only document, independent of AI quotas.
        quota = FirestoreQuota(db, document="routing")
        lease = quota.reserve(uid)
    except QuotaDenied as exc:
        raise HTTPException(429, "Routing temporarily busy or quota reached",
                            headers={"Retry-After": str(exc.retry_after)}) from None
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(503, "Routing unavailable") from None
    try:
        result = provider_routes(start, end, key)
    finally:
        try:
            quota.release(lease)
        except Exception:
            # The durable lease expires. Never retry the provider call.
            pass
    response.headers["Cache-Control"] = "private, no-store"
    return result

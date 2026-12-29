"""Citizen-only saved places, preferences and private inbox."""
from typing import Annotated
from fastapi import APIRouter, Depends, Header, HTTPException, Path, Query, Response
from firebase_admin import firestore
from pydantic import BaseModel, ConfigDict, Field

from backend.alerts import push
from backend.auth.session import verify_session_token, load_account_profiles, resolve_account_role

router = APIRouter(prefix="/me", tags=["Citizen alerts"])
DEFAULTS = {"nearbyAlerts": True, "reportUpdates": True}
PlaceId = Annotated[str, Path(pattern=r"^[A-Za-z0-9]{20}$")]
EventId = Annotated[str, Path(pattern=r"^[a-f0-9]{64}$")]


class Place(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True, str_strip_whitespace=True)
    name: str = Field(min_length=1, max_length=60)
    address: str = Field(default="", max_length=120)
    latitude: float = Field(ge=-90, le=90, allow_inf_nan=False)
    longitude: float = Field(ge=-180, le=180, allow_inf_nan=False)
    alertsEnabled: bool = True


class PushDevice(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    fid: str = Field(pattern=r"^[A-Za-z0-9_-]{22}$")


class Settings(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)
    nearbyAlerts: bool
    reportUpdates: bool


def citizen(response: Response, authorization: str | None = Header(default=None)):
    response.headers["Cache-Control"] = "private, no-store"
    uid, identifier = verify_session_token(authorization)
    try:
        profiles = load_account_profiles(uid)
    except Exception:
        raise HTTPException(503, "Account service unavailable") from None
    if resolve_account_role(identifier, *profiles) != "citizen":
        raise HTTPException(403, "Citizen account required")
    return firestore.client().collection("alertProfiles").document(uid)


Owner = Annotated[object, Depends(citizen)]


def profile(owner, tx=None):
    return owner.get(transaction=tx).to_dict() or {}


def public_place(row):
    return Place.model_validate({k: v for k, v in row.items() if k != "changedAt"})


@router.get("/saved-places")
def list_places(owner: Owner):
    places = profile(owner).get("places", {})
    return {"items": [{"id": key, **public_place(row).model_dump()}
                      for key, row in sorted(places.items())]}


def change(owner, key, place, *, creating=False):
    # One document per user serializes simultaneous writes to the three slots.
    @firestore.transactional
    def write(tx):
        places = profile(owner, tx).get("places", {})
        if creating:
            if len(places) >= 3 or key in places:
                raise HTTPException(409, "Saved place limit or ID conflict")
        elif key not in places:
            raise HTTPException(404, "Saved place not found")
        if place is None:
            del places[key]
        else:
            places[key] = {**place.model_dump(), "changedAt": firestore.SERVER_TIMESTAMP}
        # Replace the whole map, including removed keys. Keep preferences.
        tx.set(owner, {"places": places}, merge=["places"])
        return {"id": key}
    return write(firestore.client().transaction())


@router.post("/saved-places", status_code=201)
def create_place(owner: Owner, body: Place):
    return change(owner, owner.collection("slots").document().id, body, creating=True)


@router.put("/saved-places/{place_id}")
def edit_place(owner: Owner, place_id: PlaceId, body: Place):
    return change(owner, place_id, body)


@router.delete("/saved-places/{place_id}")
def delete_place(owner: Owner, place_id: PlaceId):
    return change(owner, place_id, None)


@router.get("/notification-settings")
def settings(owner: Owner):
    return profile(owner).get("settings", DEFAULTS)


@router.put("/notification-settings")
def save_settings(owner: Owner, body: Settings):
    owner.set({"settings": body.model_dump()}, merge=True)
    return body


@router.get("/notifications")
def inbox(owner: Owner, limit: int = Query(30, ge=1, le=100),
          after: str | None = Query(None, pattern=r"^[a-f0-9]{64}$")):
    items = owner.collection("notifications")
    query = items.order_by("createdAt", direction="DESCENDING").order_by("__name__", direction="DESCENDING")
    if after:
        cursor = items.document(after).get()
        if not cursor.exists:
            raise HTTPException(404, "Unknown cursor")
        query = query.start_after(cursor)
    rows = list(query.limit(limit + 1).stream())
    return {"items": [{"id": row.id, **row.to_dict()} for row in rows[:limit]],
            "next": rows[limit - 1].id if len(rows) > limit else None}


@router.patch("/notifications/{event_id}/read")
def mark_read(owner: Owner, event_id: EventId):
    item = owner.collection("notifications").document(event_id)
    if not item.get().exists:
        raise HTTPException(404, "Notification not found")
    item.update({"isRead": True})
    return {"id": event_id, "isRead": True}

@router.put("/push-device")
def register_push_device(owner: Owner, body: PushDevice):
    if not push.enabled():
        raise HTTPException(503, "Push delivery unavailable")
    push.register_device(firestore.client(), owner.id, body.fid)
    return {"registered": True}


@router.delete("/push-device")
def unregister_push_device(owner: Owner, body: PushDevice):
    push.remove_device(firestore.client(), owner.id, body.fid)
    return {"registered": False}

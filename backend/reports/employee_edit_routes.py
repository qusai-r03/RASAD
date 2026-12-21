from typing import Literal

from fastapi import APIRouter, Depends
from fastapi.security import (
    HTTPBearer,
    HTTPAuthorizationCredentials,
)

from firebase_admin import firestore

from pydantic import BaseModel, ConfigDict

from backend.reports.employee_authorization import (
    verify_employee_token,
)

from backend.reports.employee_edits import (
    edit_complaint,
)


router = APIRouter(
    prefix="/reports",
    tags=["Employee Official Editing"],
)

security = HTTPBearer()


class PriorityEdit(BaseModel):
    model_config = ConfigDict(extra="forbid")

    priority: Literal["low", "medium", "high"]


class CategoryEdit(BaseModel):
    model_config = ConfigDict(extra="forbid")

    officialCategory: Literal[
        "pothole",
        "garbage",
        "street_light",
        "water_leak",
        "damaged_sidewalk",
        "stray_dogs",
    ]


class StatusEdit(BaseModel):
    model_config = ConfigDict(extra="forbid")

    status: Literal["in_progress", "resolved"]


def authenticated_employee(
    credentials: HTTPAuthorizationCredentials = Depends(security),
):
    return verify_employee_token(credentials.credentials)


@router.patch("/{report_id}/priority")
def change_priority(
    report_id: str,
    payload: PriorityEdit,
    uid: str = Depends(authenticated_employee),
):
    return edit_complaint(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        field="priority",
        value=payload.priority,
    )


@router.patch("/{report_id}/category")
def change_category(
    report_id: str,
    payload: CategoryEdit,
    uid: str = Depends(authenticated_employee),
):
    return edit_complaint(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        field="officialCategory",
        value=payload.officialCategory,
    )


@router.patch("/{report_id}/status")
def change_status(
    report_id: str,
    payload: StatusEdit,
    uid: str = Depends(authenticated_employee),
):
    return edit_complaint(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        field="status",
        value=payload.status,
    )

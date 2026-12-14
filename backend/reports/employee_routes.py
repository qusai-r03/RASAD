from typing import Literal

from fastapi import APIRouter, Depends
from fastapi.security import (
    HTTPAuthorizationCredentials,
    HTTPBearer,
)
from firebase_admin import firestore
from pydantic import BaseModel, ConfigDict, Field

from backend.reports.employee_authorization import (
    verify_employee_token,
)
from backend.reports.employee_review import (
    review_complaint,
)


router = APIRouter(
    prefix="/reports",
    tags=["Employee Operations"],
)

security = HTTPBearer()


class ReviewRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    decision: Literal["approved", "rejected"]

    officialCategory: str | None = None

    priority: str | None = None

    rejectionReason: str | None = Field(
        default=None,
        max_length=500,
    )


@router.post("/{report_id}/review")
def review_report(
    report_id: str,
    payload: ReviewRequest,
    credentials: HTTPAuthorizationCredentials = Depends(security),
):
    uid = verify_employee_token(
        credentials.credentials
    )

    return review_complaint(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        decision=payload.decision,
        official_category=payload.officialCategory,
        priority=payload.priority,
        rejection_reason=payload.rejectionReason,
    )

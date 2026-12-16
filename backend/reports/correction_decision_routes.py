from typing import Literal

from fastapi import APIRouter, Depends
from firebase_admin import firestore
from pydantic import BaseModel, ConfigDict, Field, StrictBool

from backend.reports.employee_edit_routes import (
    authenticated_employee,
)

from backend.reports.correction_decisions import (
    decide_correction,
)


router = APIRouter(
    prefix="/reports",
    tags=["Correction Decisions"],
)


class CorrectionDecisionRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")

    decision: Literal["accepted", "rejected"]

    decisionReason: str | None = Field(
        default=None,
        max_length=500,
    )

    reopenResolved: StrictBool = False


@router.post(
    "/{report_id}/correction-requests/{request_id}/decision"
)
def decide_request(
    report_id: str,
    request_id: str,
    payload: CorrectionDecisionRequest,
    uid: str = Depends(authenticated_employee),
):
    return decide_correction(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        request_id=request_id,
        decision=payload.decision,
        decision_reason=payload.decisionReason,
        reopen_resolved=payload.reopenResolved,
    )

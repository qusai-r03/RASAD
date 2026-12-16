from fastapi import APIRouter, Depends, HTTPException, Request
from firebase_admin import firestore

from backend.reports.employee_edit_routes import (
    authenticated_employee,
)

from backend.reports.location_validation import (
    validate_location_proposal,
)


router = APIRouter(
    prefix="/reports",
    tags=["Geographic Correction Validation"],
)


async def reject_client_fields(request: Request):
    if request.query_params:
        raise HTTPException(
            422,
            "Query parameters are not accepted",
        )

    async for chunk in request.stream():
        if chunk:
            raise HTTPException(
                422,
                "Request body is not accepted",
            )


@router.post(
    "/{report_id}/location-proposals/{proposal_id}/validate"
)
def validate_proposal(
    report_id: str,
    proposal_id: str,
    uid: str = Depends(authenticated_employee),
    _: None = Depends(reject_client_fields),
):
    return validate_location_proposal(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        proposal_id=proposal_id,
    )


from backend.reports.location_application import (
    apply_location_proposal,
)


@router.post(
    "/{report_id}/location-proposals/{proposal_id}/apply"
)
def apply_proposal(
    report_id: str,
    proposal_id: str,
    uid: str = Depends(authenticated_employee),
    _: None = Depends(reject_client_fields),
):
    return apply_location_proposal(
        db=firestore.client(),
        uid=uid,
        report_id=report_id,
        proposal_id=proposal_id,
    )

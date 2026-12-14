from fastapi import APIRouter, Depends, File, Form, UploadFile, Response
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from firebase_admin import firestore
from starlette.concurrency import run_in_threadpool
from backend.reports.employee_authorization import verify_employee_token
from backend.reports.correction_images import MAX_BYTES
from backend.reports.correction_service import create_correction, get_correction_image

router = APIRouter(prefix="/reports", tags=["Correction Requests"])
security = HTTPBearer()

@router.post("/{report_id}/correction-requests", status_code=201)
async def submit(report_id: str, reasonType: str = Form(...), reason: str = Form(...), image: UploadFile | None = File(None), credentials: HTTPAuthorizationCredentials = Depends(security)):
    uid = await run_in_threadpool(verify_employee_token, credentials.credentials)
    data = None
    if image is not None:
        try:
            data = await image.read(MAX_BYTES + 1)
        finally:
            await image.close()
    return await run_in_threadpool(lambda: create_correction(firestore.client(), uid, report_id, reasonType, reason, data))

@router.get("/{report_id}/correction-requests/{request_id}/image")
def image_url(report_id: str, request_id: str, response: Response, credentials: HTTPAuthorizationCredentials = Depends(security)):
    uid = verify_employee_token(credentials.credentials)
    response.headers["Cache-Control"] = "no-store"
    return get_correction_image(firestore.client(), uid, report_id, request_id)

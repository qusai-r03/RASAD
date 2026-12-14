import logging
import re
from fastapi import HTTPException
from firebase_admin import firestore
from backend.reports.employee_authorization import verify_employee_token, is_valid_city_id
from backend.reports.correction_images import validate_image, upload_image, delete_image, signed_image_url

log = logging.getLogger(__name__)
REASONS = {"incorrect_category", "incorrect_status", "incorrect_location", "other"}


def valid_id(value):
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_-]{1,128}", value):
        raise HTTPException(400, "Invalid document ID")
    return value


def validate_reason(reason_type, reason):
    if reason_type not in REASONS or not isinstance(reason, str) or not 1 <= len(reason.strip()) <= 500:
        raise HTTPException(400, "Invalid correction reason")
    return reason.strip()


def read(ref, tx=None):
    snap = ref.get(transaction=tx) if tx is not None else ref.get()
    return snap.to_dict() if snap.exists else None


def active(profile, role):
    return bool(profile and profile.get("role") == role and profile.get("accountStatus") == "active")


def owner(db, uid, report, tx=None):
    if not active(read(db.collection("citizens").document(uid), tx), "citizen") or not report or report.get("citizenId") != uid:
        raise HTTPException(403, "Report access denied")


def create_correction(db, uid, report_id, reason_type, reason, image=None):
    valid_id(report_id)
    reason = validate_reason(reason_type, reason)
    parent = db.collection("reports").document(report_id)
    owner(db, uid, read(parent))
    ref = parent.collection("correctionRequests").document()
    public_id = None
    fmt = None
    if image is not None:
        fmt = validate_image(image)
        public_id = f"rasd/corrections/{report_id}/{ref.id}"
    data = {"reportId": report_id, "citizenId": uid, "reasonType": reason_type, "reason": reason, "status": "pending", "createdAt": firestore.SERVER_TIMESTAMP, "imagePublicId": public_id, "imageFormat": fmt, "hasImage": public_id is not None}
    @firestore.transactional
    def commit(tx):
        owner(db, uid, read(parent, tx), tx)
        tx.create(ref, data)
    if public_id:
        try:
            upload_image(image, public_id, fmt)
        except Exception:
            delete_image(public_id)
            raise
    try:
        commit(db.transaction())
    except Exception as exc:
        # Commit failures can be ambiguous. Check before deleting the asset.
        try:
            saved = read(ref)
        except Exception:
            log.error("Correction commit outcome unknown: %s", ref.id)
            raise HTTPException(503, "Correction save outcome unknown") from exc
        if saved is None:
            if public_id:
                delete_image(public_id)
            if isinstance(exc, HTTPException):
                raise
            raise HTTPException(503, "Correction could not be saved") from exc
        if any(saved.get(k) != data[k] for k in ("citizenId", "reportId", "reasonType", "reason", "imagePublicId", "imageFormat", "hasImage")):
            raise HTTPException(503, "Correction save outcome unknown") from exc
    return {"success": True, "reportId": report_id, "requestId": ref.id, "status": "pending", "hasImage": public_id is not None}


def get_correction_image(db, uid, report_id, request_id):
    valid_id(report_id)
    valid_id(request_id)
    parent = db.collection("reports").document(report_id)
    @firestore.transactional
    def check(tx):
        report = read(parent, tx)
        citizen = read(db.collection("citizens").document(uid), tx)
        employee = read(db.collection("employees").document(uid), tx)
        if not report or not ((active(citizen, "citizen") and report.get("citizenId") == uid) or (active(employee, "employee") and is_valid_city_id(employee.get("cityId")) and employee.get("cityId") == report.get("cityId"))):
            raise HTTPException(403, "Report access denied")
        request = read(parent.collection("correctionRequests").document(request_id), tx)
        if not request or request.get("reportId") != report_id or request.get("citizenId") != report.get("citizenId") or request.get("hasImage") is not True:
            raise HTTPException(404, "Image not found")
        public_id = request.get("imagePublicId")
        fmt = request.get("imageFormat")
        if public_id != f"rasd/corrections/{report_id}/{request_id}" or fmt not in ("jpg", "png", "webp"):
            raise HTTPException(404, "Image not found")
        return public_id, fmt
    public_id, fmt = check(db.transaction())
    return {"success": True, "imageUrl": signed_image_url(public_id, fmt), "expiresIn": 300}

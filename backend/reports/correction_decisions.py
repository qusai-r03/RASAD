import re

from datetime import datetime

from backend.alerts.events import enqueue
from fastapi import HTTPException
from firebase_admin import firestore
from google.api_core.exceptions import AlreadyExists

from backend.reports.employee_authorization import (
    load_authorized_employee,
    load_authorized_report,
)

from backend.reports.correction_service import (
    REASONS,
    valid_id,
)


def validate_decision(
    decision,
    decision_reason=None,
    reopen_resolved=False,
):
    if decision not in ("accepted", "rejected"):
        raise HTTPException(400, "Invalid correction decision")

    if type(reopen_resolved) is not bool:
        raise HTTPException(400, "Invalid reopening flag")

    if decision_reason is not None:
        if not isinstance(decision_reason, str):
            raise HTTPException(400, "Invalid decision reason")

        decision_reason = decision_reason.strip() or None

    if decision_reason and len(decision_reason) > 500:
        raise HTTPException(
            400,
            "Decision reason exceeds 500 characters",
        )

    if decision == "rejected" and not decision_reason:
        raise HTTPException(
            400,
            "Rejection reason is required",
        )

    if decision == "rejected" and reopen_resolved:
        raise HTTPException(
            400,
            "Rejected corrections cannot reopen complaints",
        )

    return decision_reason


def validate_request_id(request_id):
    if (
        not isinstance(request_id, str)
        or not re.fullmatch(r"[A-Za-z0-9]{20}", request_id)
    ):
        raise HTTPException(400, "Invalid correction request ID")

    return request_id


def validate_stored_request(report_id, report, correction):
    if not isinstance(correction, dict):
        raise HTTPException(404, "Correction request not found")

    if correction.get("reportId") != report_id:
        raise HTTPException(409, "Incorrect complaint reference")

    citizen_id = report.get("citizenId")

    if (
        not isinstance(citizen_id, str)
        or not citizen_id.strip()
        or correction.get("citizenId") != citizen_id
    ):
        raise HTTPException(409, "Correction ownership mismatch")

    if correction.get("status") != "pending":
        raise HTTPException(409, "Correction already decided")

    reason_type = correction.get("reasonType")

    if not isinstance(reason_type, str) or reason_type not in REASONS:
        raise HTTPException(409, "Invalid stored correction type")


def validate_reopening(report, correction, decision):
    if (
        decision != "accepted"
        or correction.get("reasonType") != "incorrect_status"
        or report.get("reviewStatus") != "approved"
        or report.get("status") != "resolved"
        or not isinstance(report.get("resolvedAt"), datetime)
    ):
        raise HTTPException(
            409,
            "Complaint is not eligible for reopening",
        )


def build_decision(
    report_id,
    request_id,
    uid,
    report,
    correction,
    decision,
    decision_reason=None,
    reopen_resolved=False,
):
    valid_id(report_id)
    validate_request_id(request_id)

    note = validate_decision(
        decision,
        decision_reason,
        reopen_resolved,
    )

    validate_stored_request(
        report_id,
        report,
        correction,
    )

    if reopen_resolved:
        validate_reopening(report, correction, decision)

    request_update = {
        "status": decision,
        "decisionReason": note,
        "decidedBy": uid,
        "decidedAt": firestore.SERVER_TIMESTAMP,
        "reopened": reopen_resolved,
    }

    report_update = {}

    if reopen_resolved:
        report_update = {
            "status": "in_progress",
            "resolvedAt": None,
            "citizenConfirmedAt": None,
            "lastCorrectionRequestId": request_id,
        }

    old_values = {
        "requestStatus": correction["status"],
        "complaintStatus": report.get("status"),
        "resolvedAt": report.get("resolvedAt"),
        "citizenConfirmedAt": report.get("citizenConfirmedAt"),
    }

    new_values = {
        "requestStatus": decision,
        "complaintStatus": (
            "in_progress"
            if reopen_resolved
            else report.get("status")
        ),
        "resolvedAt": (
            None
            if reopen_resolved
            else report.get("resolvedAt")
        ),
        "citizenConfirmedAt": (
            None
            if reopen_resolved
            else report.get("citizenConfirmedAt")
        ),
        "reopened": reopen_resolved,
        "decisionReason": note,
    }

    audit = {
        "reportId": report_id,
        "requestId": request_id,
        "actorUid": uid,
        "cityId": report["cityId"],
        "action": (
            "correction_accepted"
            if decision == "accepted"
            else "correction_rejected"
        ),
        "oldValues": old_values,
        "newValues": new_values,
        "createdAt": firestore.SERVER_TIMESTAMP,
    }

    return request_update, report_update, audit


def apply_decision(
    transaction,
    db,
    uid,
    report_id,
    request_id,
    decision,
    decision_reason=None,
    reopen_resolved=False,
):
    employee = load_authorized_employee(
        db,
        uid,
        transaction=transaction,
    )

    report_ref, report = load_authorized_report(
        db,
        employee,
        report_id,
        transaction=transaction,
    )

    request_ref = (
        report_ref.collection("correctionRequests")
        .document(request_id)
    )

    audit_ref = request_ref.collection("audit").document("decision")

    snapshot = request_ref.get(transaction=transaction)

    if not snapshot.exists:
        raise HTTPException(404, "Correction request not found")

    correction = snapshot.to_dict()

    if audit_ref.get(transaction=transaction).exists:
        raise HTTPException(409, "Decision audit already exists")

    request_update, report_update, audit = build_decision(
        report_id=report_id,
        request_id=request_id,
        uid=employee.uid,
        report=report,
        correction=correction,
        decision=decision,
        decision_reason=decision_reason,
        reopen_resolved=reopen_resolved,
    )

    transaction.update(request_ref, request_update)

    if report_update:
        transaction.update(report_ref, report_update)
        enqueue(transaction, db, report_id, "reopened")

    transaction.create(audit_ref, audit)

    return {
        "success": True,
        "reportId": report_id,
        "requestId": request_id,
        "status": decision,
        "reopened": reopen_resolved,
        "complaintStatus": audit["newValues"]["complaintStatus"],
    }


def decide_correction(
    db,
    uid,
    report_id,
    request_id,
    decision,
    decision_reason=None,
    reopen_resolved=False,
):
    valid_id(report_id)
    validate_request_id(request_id)

    note = validate_decision(
        decision,
        decision_reason,
        reopen_resolved,
    )

    @firestore.transactional
    def commit(transaction):
        return apply_decision(
            transaction=transaction,
            db=db,
            uid=uid,
            report_id=report_id,
            request_id=request_id,
            decision=decision,
            decision_reason=note,
            reopen_resolved=reopen_resolved,
        )

    try:
        return commit(db.transaction())
    except AlreadyExists as exc:
        raise HTTPException(
            409,
            "Correction already decided",
        ) from exc

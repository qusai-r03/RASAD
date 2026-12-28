from backend.alerts.events import enqueue
from fastapi import HTTPException
from firebase_admin import firestore

from backend.reports.employee_authorization import (
    load_authorized_employee,
    load_authorized_report,
)


from backend.reports.categories import VALID_CATEGORIES

VALID_PRIORITIES = frozenset({
    "low",
    "medium",
    "high",
})


def validate_review_input(
    decision,
    official_category=None,
    priority=None,
    rejection_reason=None,
):
    if decision not in ("approved", "rejected"):
        raise HTTPException(
            status_code=400,
            detail="Invalid review decision",
        )

    if decision == "approved":
        if official_category not in VALID_CATEGORIES:
            raise HTTPException(
                status_code=400,
                detail="Invalid official category",
            )

        if priority not in VALID_PRIORITIES:
            raise HTTPException(
                status_code=400,
                detail="Invalid priority",
            )

        if rejection_reason is not None:
            raise HTTPException(
                status_code=400,
                detail="Approval cannot include a rejection reason",
            )

        return {
            "officialCategory": official_category,
            "priority": priority,
            "rejectionReason": None,
        }

    if official_category is not None or priority is not None:
        raise HTTPException(
            status_code=400,
            detail="Rejection cannot change category or priority",
        )

    if not isinstance(rejection_reason, str):
        raise HTTPException(
            status_code=400,
            detail="Rejection reason is required",
        )

    rejection_reason = rejection_reason.strip()

    if not rejection_reason or len(rejection_reason) > 500:
        raise HTTPException(
            status_code=400,
            detail="Rejection reason must contain 1 to 500 characters",
        )

    return {
        "rejectionReason": rejection_reason,
    }


def validate_review_state(report):
    if report.get("reviewStatus") not in (
        None,
        "pending",
        "awaiting_review",
    ):
        raise HTTPException(
            status_code=409,
            detail="Complaint has already been reviewed",
        )

    if report.get("status") != "pending":
        raise HTTPException(
            status_code=409,
            detail="Complaint is not pending",
        )

    if (
        report.get("reviewedAt") is not None
        or report.get("reviewedBy") is not None
    ):
        raise HTTPException(
            status_code=409,
            detail="Complaint already contains review metadata",
        )


def prepare_review_changes(uid, report, decision, fields):
    validate_review_state(report)

    changes = {
        "reviewStatus": decision,
        "reviewedBy": uid,
        "reviewedAt": firestore.SERVER_TIMESTAMP,
        **fields,
    }

    updated = {**report, **changes}

    audit = {
        "reportId": report["reportId"],
        "actorUid": uid,
        "action": (
            "complaint_approved"
            if decision == "approved"
            else "complaint_rejected"
        ),
        "cityId": report["cityId"],
        "oldValues": {
            "reviewStatus": report.get("reviewStatus"),
            "officialCategory": report.get("officialCategory"),
            "priority": report.get("priority"),
        },
        "newValues": {
            "reviewStatus": updated["reviewStatus"],
            "officialCategory": updated.get("officialCategory"),
            "priority": updated.get("priority"),
            "rejectionReason": updated.get("rejectionReason"),
        },
        "createdAt": firestore.SERVER_TIMESTAMP,
    }

    return changes, audit


def review_complaint(
    db,
    uid,
    report_id,
    decision,
    official_category=None,
    priority=None,
    rejection_reason=None,
):
    if (
        not isinstance(report_id, str)
        or not report_id
        or "/" in report_id
        or report_id in (".", "..")
    ):
        raise HTTPException(
            status_code=400,
            detail="Invalid report ID",
        )

    fields = validate_review_input(
        decision,
        official_category,
        priority,
        rejection_reason,
    )

    @firestore.transactional
    def apply_review(transaction):
        employee = load_authorized_employee(
            db,
            uid,
            transaction,
        )

        reference, report = load_authorized_report(
            db,
            employee,
            report_id,
            transaction,
        )

        if report.get("reportId") != report_id:
            raise HTTPException(
                status_code=409,
                detail="Inconsistent report identity",
            )

        validate_review_state(report)

        audit_reference = (
            reference.collection("auditHistory")
            .document("initial-review")
        )

        existing_audit = audit_reference.get(
            transaction=transaction
        )

        if existing_audit.exists:
            raise HTTPException(
                status_code=409,
                detail="Review audit already exists",
            )

        changes, audit = prepare_review_changes(
            uid,
            report,
            decision,
            fields,
        )

        transaction.update(reference, changes)
        transaction.create(audit_reference, audit)
        enqueue(transaction, db, report_id, decision)

        return {
            "success": True,
            "reportId": report_id,
            "reviewStatus": decision,
        }

    return apply_review(db.transaction())

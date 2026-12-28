from datetime import datetime

from backend.alerts.events import enqueue
from fastapi import HTTPException
from firebase_admin import firestore

from backend.reports.employee_authorization import (
    load_authorized_employee,
    load_authorized_report,
)

from backend.reports.employee_review import (
    VALID_CATEGORIES,
    VALID_PRIORITIES,
)

from backend.reports.correction_service import valid_id


AUDITED_FIELDS = (
    "priority",
    "officialCategory",
    "status",
    "workStartedAt",
    "resolvedAt",
    "citizenConfirmedAt",
)

ACTIONS = {
    "priority": "priority_changed",
    "officialCategory": "category_corrected",
    "status": "resolution_changed",
}


def audited_values(report):
    return {
        field: report.get(field)
        for field in AUDITED_FIELDS
    }


def validate_edit(field, value):
    if not isinstance(field, str) or field not in ACTIONS:
        raise HTTPException(400, "Unsupported edit field")

    if not isinstance(value, str):
        raise HTTPException(400, "Invalid edit value")

    if field == "priority" and value not in VALID_PRIORITIES:
        raise HTTPException(400, "Invalid official priority")

    if (
        field == "officialCategory"
        and value not in VALID_CATEGORIES
    ):
        raise HTTPException(400, "Invalid official category")

    if (
        field == "status"
        and value not in ("in_progress", "resolved")
    ):
        raise HTTPException(400, "Invalid complaint status")


def build_changes(report, field, value):
    validate_edit(field, value)

    if report.get("reviewStatus") != "approved":
        raise HTTPException(
            409,
            "Complaint must be approved before editing",
        )

    if report.get(field) == value:
        raise HTTPException(
            409,
            "The requested value is already assigned",
        )

    if field != "status":
        return {field: value}

    current = report.get("status")

    if current == "pending" and value == "in_progress":
        if report.get("workStartedAt") is not None:
            raise HTTPException(
                409,
                "Work has already started",
            )

        if (
            report.get("resolvedAt") is not None
            or report.get("citizenConfirmedAt") is not None
        ):
            raise HTTPException(
                409,
                "Inconsistent complaint timestamps",
            )

        return {
            "status": "in_progress",
            "workStartedAt": firestore.SERVER_TIMESTAMP,
        }

    if current == "in_progress" and value == "resolved":
        if not isinstance(report.get("workStartedAt"), datetime):
            raise HTTPException(
                409,
                "Valid work start timestamp required",
            )

        if (
            report.get("resolvedAt") is not None
            or report.get("citizenConfirmedAt") is not None
        ):
            raise HTTPException(
                409,
                "Inconsistent complaint timestamps",
            )

        return {
            "status": "resolved",
            "resolvedAt": firestore.SERVER_TIMESTAMP,
        }

    raise HTTPException(
        409,
        "Invalid complaint status transition",
    )


def build_audit(
    report_id,
    uid,
    report,
    field,
    changes,
):
    old_values = audited_values(report)

    return {
        "reportId": report_id,
        "actorUid": uid,
        "action": ACTIONS[field],
        "cityId": report["cityId"],
        "oldValues": old_values,
        "newValues": {
            **old_values,
            **changes,
        },
        "createdAt": firestore.SERVER_TIMESTAMP,
    }


def apply_edit(
    transaction,
    db,
    uid,
    report_id,
    field,
    value,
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

    changes = build_changes(report, field, value)

    audit_ref = (
        report_ref.collection("auditHistory")
        .document()
    )

    event = build_audit(
        report_id,
        employee.uid,
        report,
        field,
        changes,
    )

    transaction.update(
        report_ref,
        {
            **changes,
            "lastAuditId": audit_ref.id,
        },
    )

    transaction.create(audit_ref, event)
    if field == "status":
        enqueue(transaction, db, report_id, value)

    return {
        "success": True,
        "reportId": report_id,
        "auditId": audit_ref.id,
        "action": ACTIONS[field],
        field: value,
    }


def edit_complaint(
    db,
    uid,
    report_id,
    field,
    value,
):
    valid_id(report_id)
    validate_edit(field, value)

    @firestore.transactional
    def commit(transaction):
        return apply_edit(
            transaction=transaction,
            db=db,
            uid=uid,
            report_id=report_id,
            field=field,
            value=value,
        )

    return commit(db.transaction())

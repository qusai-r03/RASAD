from fastapi import HTTPException
from firebase_admin import firestore

from backend.reports.correction_service import valid_id
from backend.reports.employee_authorization import (
    load_authorized_employee,
    load_authorized_report,
)
from backend.reports.location_validation import (
    SAME_CITY,
    validate_proposal_id,
    validate_stored_proposal,
)


def apply_location_proposal(db, uid, report_id, proposal_id):
    valid_id(report_id)
    validate_proposal_id(proposal_id)

    @firestore.transactional
    def commit(transaction):
        employee = load_authorized_employee(
            db, uid, transaction=transaction
        )

        report_ref, report = load_authorized_report(
            db, employee, report_id, transaction=transaction
        )

        proposal_ref = report_ref.collection(
            "locationProposals"
        ).document(proposal_id)

        validation_ref = proposal_ref.collection(
            "validation"
        ).document("geographic")

        audit_ref = report_ref.collection(
            "auditHistory"
        ).document("location-" + proposal_id)

        proposal_snapshot = proposal_ref.get(
            transaction=transaction
        )
        validation_snapshot = validation_ref.get(
            transaction=transaction
        )
        audit_snapshot = audit_ref.get(
            transaction=transaction
        )

        if not proposal_snapshot.exists:
            raise HTTPException(404, "Location proposal not found")

        proposal = proposal_snapshot.to_dict()

        latitude, longitude = validate_stored_proposal(
            report_id, report, proposal
        )

        if not validation_snapshot.exists:
            raise HTTPException(409, "Geographic validation required")

        validation = validation_snapshot.to_dict()

        if (
            validation.get("outcome") != SAME_CITY
            or validation.get("reportId") != report_id
            or validation.get("proposalId") != proposal_id
            or validation.get("applied") is not False
            or audit_snapshot.exists
        ):
            raise HTTPException(409, "Proposal cannot be applied")

        assignment = validation.get("resolvedAssignment")

        if (
            not isinstance(assignment, dict)
            or assignment.get("cityId") != employee.city_id
            or assignment.get("cityId") != report.get("cityId")
        ):
            raise HTTPException(403, "Cross-city correction denied")

        proposed = validation.get("proposedLocation")

        if not isinstance(proposed, dict) or (
            proposed.get("latitude") != latitude
            or proposed.get("longitude") != longitude
        ):
            raise HTTPException(409, "Validated coordinates changed")

        original = validation.get("originalLocation")

        if not isinstance(original, dict) or any(
            original.get(field) != report.get(field)
            for field in (
                "latitude", "longitude", "cityId",
                "cityName", "areaId", "areaName"
            )
        ):
            raise HTTPException(409, "Original location changed")

        # Week 4 supports the first trusted correction.
        # Further corrections require versioned proposal snapshots.
        if (
            report.get("officialLatitude") is not None
            or report.get("officialLongitude") is not None
        ):
            raise HTTPException(
                409, "An official location correction already exists"
            )

        area_id = assignment.get("areaId")
        area_name = assignment.get("areaName")

        if (
            not isinstance(area_id, str)
            or not area_id.strip()
            or not isinstance(area_name, str)
            or not area_name.strip()
        ):
            area_id = None
            area_name = None

        changes = {
            "officialLatitude": latitude,
            "officialLongitude": longitude,
            "officialAreaId": area_id,
            "officialAreaName": area_name,
        }

        transaction.update(report_ref, {
            **changes,
            "lastAuditId": audit_ref.id,
        })

        transaction.update(proposal_ref, {
            "status": "applied",
            "appliedBy": uid,
            "appliedAt": firestore.SERVER_TIMESTAMP,
        })

        transaction.update(validation_ref, {
            "applied": True,
        })

        transaction.create(audit_ref, {
            "reportId": report_id,
            "proposalId": proposal_id,
            "actorUid": uid,
            "cityId": employee.city_id,
            "action": "location_corrected",
            "reason": proposal["reason"],
            "oldValues": {
                field: report.get(field)
                for field in changes
            },
            "newValues": changes,
            "createdAt": firestore.SERVER_TIMESTAMP,
        })

        return {
            "success": True,
            "reportId": report_id,
            "proposalId": proposal_id,
            "applied": True,
            **changes,
        }

    return commit(db.transaction())

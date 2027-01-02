import math
import re

from datetime import datetime

from fastapi import HTTPException
from firebase_admin import firestore
from google.api_core.exceptions import AlreadyExists

from backend.geography.service import (
    AmbiguousLocationError,
    GeographicAssignmentError,
    GeographicConfigurationError,
    InvalidCoordinatesError,
    UnsupportedLocationError,
)

from backend.geography.service import (
    LocationIQGeographicAssignmentService,
)


def get_geographic_service():
    """
    LocationIQ validates the city. Only the bundled ADM3 dataset can
    supply a statistical area for official corrections.

    Synthetic GeoJSON fixtures must never provide official
    geographic assignments for correction proposals.
    """
    return LocationIQGeographicAssignmentService(
        geojson_path=None,
        use_jordan_areas=True,
    )


from backend.reports.correction_service import valid_id

from backend.reports.employee_authorization import (
    is_valid_city_id,
    load_authorized_employee,
    load_authorized_report,
)


PENDING = "pending_geographic_validation"

SAME_CITY = "validated_same_city"
TRANSFER_REVIEW = "requires_transfer_review"
LOCATION_REVIEW = "requires_geographic_review"


def validate_proposal_id(proposal_id):
    if (
        not isinstance(proposal_id, str)
        or not re.fullmatch(r"[A-Za-z0-9]{20}", proposal_id)
    ):
        raise HTTPException(400, "Invalid location proposal ID")

    return proposal_id


def validate_coordinates(latitude, longitude):
    for value, limit in (
        (latitude, 90),
        (longitude, 180),
    ):
        if (
            type(value) not in (int, float)
            or not -limit <= value <= limit
            or not math.isfinite(value)
        ):
            raise HTTPException(
                409,
                "Invalid stored geographic coordinates",
            )

    return float(latitude), float(longitude)


def validate_stored_proposal(report_id, report, proposal):
    if not isinstance(proposal, dict):
        raise HTTPException(404, "Location proposal not found")

    if report.get("reviewStatus") != "approved":
        raise HTTPException(
            409,
            "An approved complaint is required",
        )

    if proposal.get("status") != PENDING:
        raise HTTPException(
            409,
            "Proposal is not awaiting geographic validation",
        )

    if proposal.get("reportId") != report_id:
        raise HTTPException(
            409,
            "Proposal report reference mismatch",
        )

    if proposal.get("cityId") != report.get("cityId"):
        raise HTTPException(
            409,
            "Proposal city mismatch",
        )

    actor = proposal.get("actorUid")

    if not isinstance(actor, str) or not actor.strip():
        raise HTTPException(
            409,
            "Missing proposal author",
        )

    reason = proposal.get("reason")

    if (
        not isinstance(reason, str)
        or not reason.strip()
        or len(reason) > 500
    ):
        raise HTTPException(
            409,
            "Invalid stored proposal reason",
        )

    if not isinstance(proposal.get("createdAt"), datetime):
        raise HTTPException(
            409,
            "Invalid proposal creation timestamp",
        )

    current = validate_coordinates(
        report.get("latitude"),
        report.get("longitude"),
    )

    original = validate_coordinates(
        proposal.get("originalLatitude"),
        proposal.get("originalLongitude"),
    )

    proposed = validate_coordinates(
        proposal.get("proposedLatitude"),
        proposal.get("proposedLongitude"),
    )

    if original != current:
        raise HTTPException(
            409,
            "Complaint coordinates changed after proposal creation",
        )

    if proposed == original:
        raise HTTPException(
            409,
            "Proposed coordinates are unchanged",
        )

    return proposed


def resolve_assignment(latitude, longitude):
    try:
        service = get_geographic_service()

        assignment = service.resolve(
            latitude=latitude,
            longitude=longitude,
        )

    except InvalidCoordinatesError as exc:
        raise HTTPException(
            409,
            "Invalid location coordinates",
        ) from exc

    except UnsupportedLocationError:
        return None, "unsupported_location"

    except AmbiguousLocationError:
        return None, "ambiguous_location"

    except GeographicConfigurationError as exc:
        raise HTTPException(
            503,
            "Geographic configuration unavailable",
        ) from exc

    except GeographicAssignmentError as exc:
        raise HTTPException(
            503,
            "Geographic lookup temporarily unavailable",
        ) from exc

    if (
        not is_valid_city_id(assignment.city_id)
        or not isinstance(assignment.city_name, str)
        or not assignment.city_name.strip()
    ):
        raise HTTPException(
            503,
            "Invalid geographic assignment response",
        )

    area_id = assignment.area_id
    area_name = assignment.area_name

    if (
        not isinstance(area_id, str)
        or not area_id.strip()
        or not isinstance(area_name, str)
        or not area_name.strip()
    ):
        area_id = None
        area_name = None

    return {
        "cityId": assignment.city_id,
        "cityName": assignment.city_name,
        "areaId": area_id,
        "areaName": area_name,
    }, None


def build_validation(
    report_id,
    proposal_id,
    uid,
    report,
    proposal,
    assignment,
    issue,
):
    if assignment is None:
        outcome = LOCATION_REVIEW

    elif assignment["cityId"] == report["cityId"]:
        outcome = SAME_CITY

    else:
        outcome = TRANSFER_REVIEW

    return {
        "reportId": report_id,
        "proposalId": proposal_id,
        "actorUid": uid,
        "proposalActorUid": proposal["actorUid"],
        "action": "location_proposal_validated",
        "outcome": outcome,
        "issue": issue,
        "applied": False,
        "originalLocation": {
            "latitude": report["latitude"],
            "longitude": report["longitude"],
            "cityId": report["cityId"],
            "cityName": report.get("cityName"),
            "areaId": report.get("areaId"),
            "areaName": report.get("areaName"),
        },
        "proposedLocation": {
            "latitude": proposal["proposedLatitude"],
            "longitude": proposal["proposedLongitude"],
        },
        "resolvedAssignment": assignment,
        "createdAt": firestore.SERVER_TIMESTAMP,
    }


def read_context(
    db,
    uid,
    report_id,
    proposal_id,
    transaction=None,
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

    proposal_ref = (
        report_ref.collection("locationProposals")
        .document(proposal_id)
    )

    validation_ref = (
        proposal_ref.collection("validation")
        .document("geographic")
    )

    proposal_snapshot = proposal_ref.get(
        transaction=transaction,
    )

    if not proposal_snapshot.exists:
        raise HTTPException(
            404,
            "Location proposal not found",
        )

    proposal = proposal_snapshot.to_dict()

    coordinates = validate_stored_proposal(
        report_id,
        report,
        proposal,
    )

    if validation_ref.get(transaction=transaction).exists:
        raise HTTPException(
            409,
            "Location proposal already validated",
        )

    return (
        employee,
        report,
        proposal,
        validation_ref,
        coordinates,
    )


def validate_location_proposal(
    db,
    uid,
    report_id,
    proposal_id,
):
    valid_id(report_id)
    validate_proposal_id(proposal_id)

    (
        initial_employee,
        initial_report,
        initial_proposal,
        _,
        coordinates,
    ) = read_context(
        db,
        uid,
        report_id,
        proposal_id,
    )

    # Geographic network calls remain outside the transaction.
    assignment, issue = resolve_assignment(*coordinates)

    @firestore.transactional
    def commit(transaction):
        (
            employee,
            report,
            proposal,
            validation_ref,
            current_coordinates,
        ) = read_context(
            db,
            uid,
            report_id,
            proposal_id,
            transaction=transaction,
        )

        if employee.city_id != initial_employee.city_id:
            raise HTTPException(
                409,
                "Employee city changed during validation",
            )

        if (
            proposal != initial_proposal
            or current_coordinates != coordinates
        ):
            raise HTTPException(
                409,
                "Proposal changed during validation",
            )

        for field in (
            "latitude",
            "longitude",
            "cityId",
            "cityName",
            "areaId",
            "areaName",
            "citizenId",
            "reviewStatus",
        ):
            if report.get(field) != initial_report.get(field):
                raise HTTPException(
                    409,
                    "Complaint changed during geographic validation",
                )

        record = build_validation(
            report_id=report_id,
            proposal_id=proposal_id,
            uid=employee.uid,
            report=report,
            proposal=proposal,
            assignment=assignment,
            issue=issue,
        )

        transaction.create(validation_ref, record)
        transaction.update(validation_ref.parent.parent, {
            "validationOutcome": record["outcome"],
            "validatedAt": firestore.SERVER_TIMESTAMP,
        })

        return {
            "success": True,
            "reportId": report_id,
            "proposalId": proposal_id,
            "outcome": record["outcome"],
            "issue": issue,
            "applied": False,
            "resolvedAssignment": assignment,
        }

    try:
        return commit(db.transaction())

    except AlreadyExists as exc:
        raise HTTPException(
            409,
            "Location proposal already validated",
        ) from exc

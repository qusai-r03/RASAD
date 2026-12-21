"""Read-only aggregate audit. No document IDs, personal data or credentials printed."""
import argparse
import json
import os
from collections import Counter

from backend.reports.categories import READABLE_CATEGORIES
from backend.geography.service import LocationIQGeographicAssignmentService

PROJECT = "rasd-5896e"
CITY_IDS = frozenset(v[0] for v in LocationIQGeographicAssignmentService._CITY_ALIASES.values())


def city_state(value):
    if value is None or value == "":
        return "missing"
    if not isinstance(value, str) or value not in CITY_IDS:
        return "not_in_backend_registry"
    return "valid"


def audit(employees, reports):
    employee_counts, report_counts = Counter(), Counter()
    active_cities, report_cities = Counter(), Counter()
    for row in employees:
        employee_counts["total"] += 1
        active = row.get("role") == "employee" and row.get("accountStatus") == "active"
        state = city_state(row.get("cityId"))
        employee_counts["city_" + state] += 1
        if active:
            employee_counts["active"] += 1
            employee_counts["active_city_" + state] += 1
            if state == "valid":
                active_cities[row["cityId"]] += 1
        if state == "valid" and not (isinstance(row.get("cityName"), str) and row["cityName"].strip()):
            employee_counts["missing_city_name"] += 1
    for row in reports:
        report_counts["total"] += 1
        state = city_state(row.get("cityId"))
        report_counts["city_" + state] += 1
        if state == "valid":
            report_cities[row["cityId"]] += 1
            if not (isinstance(row.get("cityName"), str) and row["cityName"].strip()):
                report_counts["missing_city_name"] += 1
        if state != "valid" and row.get("municipalityId"):
            report_counts["legacy_municipality_without_valid_city"] += 1
        aid, aname = row.get("areaId"), row.get("areaName")
        if aid is None and aname is None:
            report_counts["area_unknown"] += 1
        elif not all(isinstance(x, str) and x.strip() for x in (aid, aname)):
            report_counts["area_inconsistent"] += 1
        review = row.get("reviewStatus")
        if review is None or review in ("pending", "awaiting_review"):
            report_counts["awaiting_or_legacy_review"] += 1
            if row.get("status") in ("in_progress", "resolved"):
                report_counts["legacy_operational_status_needs_review"] += 1
        elif review == "approved":
            report_counts["approved"] += 1
            if (not isinstance(row.get("officialCategory"), str)
                    or row["officialCategory"] not in READABLE_CATEGORIES):
                report_counts["approved_category_invalid"] += 1
        elif review == "rejected":
            report_counts["rejected"] += 1
        else:
            report_counts["unknown_review_status"] += 1
        if row.get("status") not in ("pending", "in_progress", "resolved"):
            report_counts["unknown_operational_status"] += 1
        if row.get("status") in ("in_progress", "resolved") and not row.get("workStartedAt"):
            report_counts["missing_work_started_at"] += 1
        if row.get("status") == "resolved" and not row.get("resolvedAt"):
            report_counts["missing_resolved_at"] += 1
        if not (isinstance(row.get("citizenId"), str) and row["citizenId"].strip()):
            report_counts["missing_citizen_id"] += 1
    return {
        "employees": dict(employee_counts),
        "reports": dict(report_counts),
        "active_employees_by_city": dict(sorted(active_cities.items())),
        "reports_by_city": dict(sorted(report_cities.items())),
        "cities_with_reports_but_no_active_employee": sorted(report_cities.keys() - active_cities.keys()),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, choices=[PROJECT])
    parser.add_argument("--read-only", action="store_true", required=True)
    args = parser.parse_args()
    if os.environ.get("FIRESTORE_EMULATOR_HOST") or os.environ.get("FIREBASE_AUTH_EMULATOR_HOST"):
        raise SystemExit("Refusing production inventory with emulator environment variables set.")
    import google.auth
    from google.cloud import firestore
    creds, _ = google.auth.default(scopes=["https://www.googleapis.com/auth/datastore"])
    db = firestore.Client(project=args.project, credentials=creds)
    def rows(collection, fields):
        for snap in db.collection(collection).select(fields).stream():
            yield snap.to_dict()
    result = audit(
        rows("employees", ["role", "accountStatus", "cityId", "cityName"]),
        rows("reports", ["cityId", "cityName", "municipalityId", "areaId", "areaName",
                         "reviewStatus", "officialCategory", "status", "workStartedAt",
                         "resolvedAt", "citizenId"]),
    )
    print(json.dumps({"project": args.project, "mode": "read-only", **result}, indent=2))


if __name__ == "__main__":
    main()

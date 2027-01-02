"""Inventory report area gaps. Defaults to read-only. No reverse-geocoding calls."""
import argparse
from collections import Counter
import json

from backend.geography.jordan_areas import area_at, valid_coordinates

PROJECT = "rasd-5896e"
FIELDS = ("cityId", "latitude", "longitude", "officialLatitude", "officialLongitude",
          "areaId", "areaName", "officialAreaId", "officialAreaName")


def plan(report):
    official = any(report.get(k) is not None for k in ("officialLatitude", "officialLongitude"))
    if official:
        lat, lon = report.get("officialLatitude"), report.get("officialLongitude")
        fields = ("officialAreaId", "officialAreaName")
    else:
        lat, lon = report.get("latitude"), report.get("longitude")
        fields = ("areaId", "areaName")
    if not valid_coordinates(lat, lon):
        return "invalid_coordinates", {}
    if any(report.get(k) not in (None, "") for k in fields):
        return "existing_or_partial_area", {}
    result = area_at(report.get("cityId"), lat, lon)
    if not result:
        return "no_unique_matching_area", {}
    return ("official" if official else "original"), dict(zip(fields, result))


def inspect_report(snapshot, transaction=None):
    report = snapshot.to_dict() or {}
    reason, patch = plan(report)
    if not patch:
        return reason, {}
    # An open correction holds a snapshot of the original area fields.
    # Require an applied correction matching the coordinate pair for official data.
    confirmed = False
    proposals = snapshot.reference.collection("locationProposals")
    for proposal in proposals.select(["status", "proposedLatitude", "proposedLongitude",
                                      "cityId", "reportId"]).stream(transaction=transaction):
        row = proposal.to_dict()
        if row.get("status") != "applied":
            return "review_proposal", {}
        if (row.get("reportId") == snapshot.id and row.get("cityId") == report["cityId"]
                and row.get("proposedLatitude") == report.get("officialLatitude")
                and row.get("proposedLongitude") == report.get("officialLongitude")):
            confirmed = True
    if reason == "official" and not confirmed:
        return "unconfirmed_official", {}
    if transaction is not None:
        transaction.update(snapshot.reference, patch)
    return reason, patch


def main():
    from google.cloud import firestore
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, choices=[PROJECT])
    parser.add_argument("--apply", action="store_true", help="Write only missing area pairs")
    args = parser.parse_args()
    db = firestore.Client(project=args.project)
    counts, areas = Counter(), Counter()
    writes = 0

    @firestore.transactional
    def recheck(transaction, ref):
        current = ref.get(transaction=transaction, field_paths=FIELDS)
        if not current.exists:
            return "deleted", {}
        return inspect_report(current, transaction)

    reports = db.collection("reports").select(FIELDS).order_by("__name__").limit(100)
    cursor = None
    while True:
        page = list((reports.start_after(cursor) if cursor else reports).stream())
        if not page:
            break
        for snap in page:
            if args.apply and plan(snap.to_dict())[1]:
                reason, changes = recheck(db.transaction(), snap.reference)
                writes += int(bool(changes))
            else:
                reason, changes = inspect_report(snap)
            counts[reason] += 1
            if changes:
                areas[changes.get("areaId") or changes["officialAreaId"]] += 1
        cursor = page[-1]
        if len(page) < 100:
            break
    print(json.dumps({"mode": "apply" if args.apply else "dry-run", "counts": counts,
                      "matched_by_area": areas, "writes": writes}, indent=2))


if __name__ == "__main__":
    main()

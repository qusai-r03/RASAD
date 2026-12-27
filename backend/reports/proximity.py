"""Pure proximity calculations for approved reports. No database or FCM I/O."""
from dataclasses import dataclass
from math import asin, cos, isfinite, isclose, radians, sin, sqrt
import re
from typing import Iterable, Mapping

EARTH_RADIUS_M = 6_371_008.8
DEFAULT_RADIUS_M = 500.0


def _number(value):
    if isinstance(value, bool) or not isinstance(value, (float, int)):
        raise ValueError("Expected a finite number")
    try:
        value = float(value)
    except OverflowError as exc:
        raise ValueError("Number out of range") from exc
    if not isfinite(value):
        raise ValueError("Expected a finite number")
    return value


def _id(value):
    if not isinstance(value, str) or not value or value != value.strip():
        raise ValueError("Missing or invalid identifier")
    return value


@dataclass(frozen=True)
class Point:
    latitude: float
    longitude: float
    accuracy_m: float | None = None

    def __post_init__(self):
        if abs(_number(self.latitude)) > 90 or abs(_number(self.longitude)) > 180:
            raise ValueError("Coordinates out of bounds")
        if self.accuracy_m is not None and _number(self.accuracy_m) < 0:
            raise ValueError("Negative GPS accuracy")


@dataclass(frozen=True)
class SavedPlace:
    owner_id: str
    place_id: str
    point: Point
    enabled: bool
    radius_m: float = DEFAULT_RADIUS_M

    def __post_init__(self):
        _id(self.owner_id)
        _id(self.place_id)
        if not isinstance(self.point, Point) or type(self.enabled) is not bool:
            raise ValueError("Invalid saved place")
        if _number(self.radius_m) <= 0:
            raise ValueError("Radius must be positive")


@dataclass(frozen=True)
class Match:
    report_id: str
    place_id: str
    distance_m: float
    # None if either location lacks an accuracy estimate.
    boundary_uncertain: bool | None


def distance_m(a: Point, b: Point) -> float:
    """Haversine distance between two observed positions, without rounding."""
    lat1, lat2 = radians(a.latitude), radians(b.latitude)
    delta_lon = radians(b.longitude - a.longitude)
    hav = (sin((lat2 - lat1) / 2) ** 2
           + cos(lat1) * cos(lat2) * sin(delta_lon / 2) ** 2)
    return 2 * EARTH_RADIUS_M * asin(sqrt(max(0.0, min(1.0, hav))))


def format_distance(metres: float) -> str:
    metres = _number(metres)
    if metres < 0:
        raise ValueError("Negative distance")
    return f"{metres:.0f} م" if metres < 1000 else f"{metres / 1000:.2f} كم"


def report_point(report: Mapping) -> Point:
    """Match the shared map: an invalid official pair never uses the old point."""
    corrected = any(report.get(key) is not None
                    for key in ("officialLatitude", "officialLongitude"))
    lat = report.get("officialLatitude" if corrected else "latitude")
    lon = report.get("officialLongitude" if corrected else "longitude")
    accuracy = report.get("officialAccuracy" if corrected else "accuracy")
    point = Point(lat, lon)
    try:
        return Point(point.latitude, point.longitude, accuracy)
    except ValueError:
        # Valid coordinates remain usable, but invalid accuracy is unknown.
        return point


def nearby_reports(
    owner_id: str, reports: Iterable[Mapping], places: Iterable[SavedPlace],
) -> list[Match]:
    """Use authorized server snapshots, one current version per report ID.

    One nearest enabled matching place per report and recipient. Use raw
    center distance for eligibility and flag uncertainty separately.
    """
    _id(owner_id)
    enabled = [p for p in places if p.owner_id == owner_id and p.enabled]
    if not enabled:
        return []
    matches = {}
    for report in reports:
        if not isinstance(report, Mapping) or report.get("reviewStatus") != "approved":
            continue
        try:
            report_id = _id(report.get("reportId"))
            point = report_point(report)
        except ValueError:
            continue
        for place in enabled:
            distance = distance_m(point, place.point)
            radius = place.radius_m
            # Allow only floating-point noise at the inclusive boundary.
            if distance > radius and not isclose(distance, radius, rel_tol=0, abs_tol=1e-8):
                continue
            previous = matches.get(report_id)
            if previous and (previous.distance_m, previous.place_id) <= (distance, place.place_id):
                continue
            uncertain = None
            if point.accuracy_m is not None and place.point.accuracy_m is not None:
                error = point.accuracy_m + place.point.accuracy_m
                uncertain = distance + error > radius + 1e-8
            matches[report_id] = Match(report_id, place.place_id, distance, uncertain)
    return sorted(matches.values(), key=lambda item: (item.distance_m, item.report_id))


def match_approved_report(
    report: Mapping, places: Iterable[SavedPlace],
) -> dict[str, Match]:
    """One nearest enabled place per recipient for an active approved report.

    Input must be a trusted current report snapshot with reportId injected
    from its document ID, and validated saved places from the trusted
    backend. This function calculates candidates only: the notification
    backend must verify active ownership/preferences, detect the approval
    transition, persist deduplication, and deliver notifications separately.
    """
    if not isinstance(report, Mapping) or report.get("reviewStatus") != "approved":
        return {}
    status = re.sub(r"[\s_-]+", "", str(report.get("status")).lower())
    if status not in ("pending", "inprogress"):
        return {}
    try:
        _id(report.get("reportId"))
        report_point(report)
    except ValueError:
        return {}

    by_owner: dict[str, list[SavedPlace]] = {}
    for place in places:
        if not isinstance(place, SavedPlace):
            raise ValueError("Expected validated saved places")
        if place.enabled:
            by_owner.setdefault(place.owner_id, []).append(place)
    result = {}
    for owner_id in sorted(by_owner):
        matches = nearby_reports(owner_id, [report], by_owner[owner_id])
        if matches:
            result[owner_id] = matches[0]
    return result

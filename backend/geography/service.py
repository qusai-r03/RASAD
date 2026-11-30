
import json
import math
from dataclasses import dataclass
from pathlib import Path

from shapely.geometry import Point, shape


class GeographicAssignmentError(Exception):
    """Base exception for geographic assignment errors."""


class InvalidCoordinatesError(GeographicAssignmentError):
    """Coordinates are invalid or outside valid GPS ranges."""


class UnsupportedLocationError(GeographicAssignmentError):
    """Coordinates do not belong to a supported geographic area."""


class GeographicConfigurationError(GeographicAssignmentError):
    """Geographic boundary data is missing or invalid."""


class AmbiguousLocationError(GeographicAssignmentError):
    """Coordinates match multiple geographic areas."""


@dataclass(frozen=True)
class GeographicAssignment:
    municipality_id: str
    area_id: str
    area_name: str

    def to_firestore_fields(self) -> dict:
        return {
            "municipalityId": self.municipality_id,
            "areaId": self.area_id,
            "areaName": self.area_name,
        }


class GeographicAssignmentService:
    """
    Determine municipality and area using approved GeoJSON polygons.

    Expected GeoJSON structure:
    FeatureCollection containing Polygon/MultiPolygon features.

    Each feature must contain:
        municipalityId
        areaId
        areaName
    """

    def __init__(self, geojson_path: str | Path):
        self.geojson_path = Path(geojson_path)

        if not self.geojson_path.is_file():
            raise GeographicConfigurationError(
                f"Geographic boundary file not found: {self.geojson_path}"
            )

        try:
            with self.geojson_path.open(
                "r",
                encoding="utf-8",
            ) as file:
                data = json.load(file)
        except (OSError, ValueError) as exc:
            raise GeographicConfigurationError(
                "Unable to load geographic boundary data"
            ) from exc

        if (
            not isinstance(data, dict)
            or data.get("type") != "FeatureCollection"
            or not isinstance(data.get("features"), list)
            or not data["features"]
        ):
            raise GeographicConfigurationError(
                "Expected a nonempty GeoJSON FeatureCollection"
            )

        self._areas = []
        used_area_ids = set()

        for feature in data["features"]:
            if not isinstance(feature, dict):
                raise GeographicConfigurationError(
                    "Invalid geographic feature"
                )

            properties = feature.get("properties")

            if not isinstance(properties, dict):
                raise GeographicConfigurationError(
                    "Invalid geographic feature properties"
                )

            municipality_id = properties.get("municipalityId")
            area_id = properties.get("areaId")
            area_name = properties.get("areaName")

            values = (
                municipality_id,
                area_id,
                area_name,
            )

            if any(
                not isinstance(value, str) or not value.strip()
                for value in values
            ):
                raise GeographicConfigurationError(
                    "Every area must define municipalityId, "
                    "areaId, and areaName"
                )

            municipality_id = municipality_id.strip()
            area_id = area_id.strip()
            area_name = area_name.strip()

            if area_id in used_area_ids:
                raise GeographicConfigurationError(
                    f"Duplicate areaId: {area_id}"
                )

            used_area_ids.add(area_id)

            try:
                geometry = shape(feature.get("geometry"))
            except (TypeError, ValueError, AttributeError) as exc:
                raise GeographicConfigurationError(
                    f"Invalid geometry for area: {area_id}"
                ) from exc

            if (
                geometry.geom_type not in ("Polygon", "MultiPolygon")
                or geometry.is_empty
                or not geometry.is_valid
            ):
                raise GeographicConfigurationError(
                    f"Invalid polygon for area: {area_id}"
                )

            assignment = GeographicAssignment(
                municipality_id=municipality_id,
                area_id=area_id,
                area_name=area_name,
            )

            self._areas.append((geometry, assignment))

    def resolve(
        self,
        latitude: float,
        longitude: float,
    ) -> GeographicAssignment:

        if (
            isinstance(latitude, bool)
            or isinstance(longitude, bool)
            or not isinstance(latitude, (int, float))
            or not isinstance(longitude, (int, float))
            or not math.isfinite(latitude)
            or not math.isfinite(longitude)
            or not -90 <= latitude <= 90
            or not -180 <= longitude <= 180
        ):
            raise InvalidCoordinatesError(
                "Invalid latitude or longitude"
            )

        # GeoJSON and Shapely use longitude first.
        point = Point(longitude, latitude)

        matches = [
            assignment
            for polygon, assignment in self._areas
            if polygon.contains(point)
        ]

        if len(matches) == 1:
            return matches[0]

        if len(matches) > 1:
            raise AmbiguousLocationError(
                "Coordinates match multiple geographic areas"
            )

        raise UnsupportedLocationError(
            "No approved geographic area contains these coordinates"
        )

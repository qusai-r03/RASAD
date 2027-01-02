
import json
import math
import os
import unicodedata

from dataclasses import dataclass
from pathlib import Path
from typing import Callable
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import urlopen

from shapely.geometry import Point, shape

from backend.geography.jordan_areas import area_at
from backend.geography.municipal_localities import governorate_city_ids, locality_city_ids


# ============================================================
# EXCEPTIONS
# ============================================================

class GeographicAssignmentError(Exception):
    """Base exception for geographic assignment errors."""


class InvalidCoordinatesError(GeographicAssignmentError):
    """Coordinates are invalid or outside GPS ranges."""


class UnsupportedLocationError(GeographicAssignmentError):
    """Coordinates are outside supported cities."""

    def __init__(self, message, *, public_detail=None):
        super().__init__(message)
        self.public_detail = public_detail


class GeographicConfigurationError(GeographicAssignmentError):
    """Geographic boundary configuration is invalid."""


class AmbiguousLocationError(GeographicAssignmentError):
    """Coordinates match multiple cities or areas."""


# ============================================================
# GEOGRAPHIC ASSIGNMENT MODEL
# ============================================================

@dataclass(frozen=True)
class GeographicAssignment:
    city_id: str
    city_name: str
    area_id: str | None = None
    area_name: str | None = None

    def to_firestore_fields(self) -> dict:
        return {
            "cityId": self.city_id,
            "cityName": self.city_name,
            "areaId": self.area_id,
            "areaName": self.area_name,
        }


# ============================================================
# GEOJSON + SHAPELY GEOGRAPHIC ASSIGNMENT
# ============================================================

class GeographicAssignmentService:
    """
    Assign a report to a supported city and, when possible,
    a specific area using GeoJSON polygons.

    The GeoJSON must be a FeatureCollection.

    City features:
        featureType = "city"
        cityId
        cityName

    Area features:
        featureType = "area"
        cityId
        cityName
        areaId
        areaName

    Every area must be covered by its city's polygon.

    A known city without a matched area returns:
        area_id = None
        area_name = None

    A location outside supported cities is rejected.
    """

    def __init__(self, geojson_path: str | Path):
        self.geojson_path = Path(geojson_path)

        if not self.geojson_path.is_file():
            raise GeographicConfigurationError(
                "Geographic boundary file not found: "
                f"{self.geojson_path}"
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

        # GeoJSON must use WGS84 longitude/latitude.
        if "crs" in data:
            raise GeographicConfigurationError(
                "GeoJSON must use WGS84 longitude/latitude "
                "coordinates without a custom CRS"
            )

        self._cities = {}
        self._areas = []

        used_area_ids = set()

        # ----------------------------------------------------
        # Register city boundaries
        # ----------------------------------------------------

        for feature in data["features"]:
            properties, geometry = self._parse_feature(
                feature
            )

            if properties.get("featureType") != "city":
                continue

            city_id = self._required_string(
                properties,
                "cityId",
            )

            city_name = self._required_string(
                properties,
                "cityName",
            )

            if city_id in self._cities:
                raise GeographicConfigurationError(
                    f"Duplicate cityId: {city_id}"
                )

            self._cities[city_id] = (
                city_name,
                geometry,
            )

        if not self._cities:
            raise GeographicConfigurationError(
                "GeoJSON must contain at least one city polygon"
            )

        # ----------------------------------------------------
        # Register area boundaries
        # ----------------------------------------------------

        for feature in data["features"]:
            properties, geometry = self._parse_feature(
                feature
            )

            feature_type = properties.get("featureType")

            if feature_type == "city":
                continue

            if feature_type != "area":
                raise GeographicConfigurationError(
                    f"Unsupported featureType: {feature_type}"
                )

            city_id = self._required_string(
                properties,
                "cityId",
            )

            city_name = self._required_string(
                properties,
                "cityName",
            )

            area_id = self._required_string(
                properties,
                "areaId",
            )

            area_name = self._required_string(
                properties,
                "areaName",
            )

            if city_id not in self._cities:
                raise GeographicConfigurationError(
                    f"Area {area_id} references "
                    f"unknown cityId: {city_id}"
                )

            registered_name, city_geometry = (
                self._cities[city_id]
            )

            if city_name != registered_name:
                raise GeographicConfigurationError(
                    f"Inconsistent cityName for {city_id}"
                )

            if area_id in used_area_ids:
                raise GeographicConfigurationError(
                    f"Duplicate areaId: {area_id}"
                )

            if not city_geometry.covers(geometry):
                raise GeographicConfigurationError(
                    f"Area {area_id} is outside "
                    f"the boundaries of {city_id}"
                )

            used_area_ids.add(area_id)

            assignment = GeographicAssignment(
                city_id=city_id,
                city_name=city_name,
                area_id=area_id,
                area_name=area_name,
            )

            self._areas.append(
                (city_id, geometry, assignment)
            )

    # --------------------------------------------------------
    # Validation helpers
    # --------------------------------------------------------

    @staticmethod
    def _required_string(
        properties: dict,
        key: str,
    ) -> str:

        value = properties.get(key)

        if (
            not isinstance(value, str)
            or not value.strip()
        ):
            raise GeographicConfigurationError(
                f"Missing or invalid geographic field: {key}"
            )

        return value.strip()

    @staticmethod
    def _parse_feature(feature):

        if (
            not isinstance(feature, dict)
            or feature.get("type") != "Feature"
            or not isinstance(
                feature.get("properties"),
                dict,
            )
        ):
            raise GeographicConfigurationError(
                "Invalid GeoJSON feature"
            )

        try:
            geometry = shape(
                feature.get("geometry")
            )

        except (
            TypeError,
            ValueError,
            AttributeError,
        ) as exc:
            raise GeographicConfigurationError(
                "Invalid geographic geometry"
            ) from exc

        if (
            geometry.geom_type not in (
                "Polygon",
                "MultiPolygon",
            )
            or geometry.is_empty
            or not geometry.is_valid
        ):
            raise GeographicConfigurationError(
                "Only valid Polygon or MultiPolygon "
                "geometries are supported"
            )

        return feature["properties"], geometry

    # --------------------------------------------------------
    # Resolve coordinates using GeoJSON
    # --------------------------------------------------------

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

        # Shapely uses longitude first.
        point = Point(
            longitude,
            latitude,
        )

        # Identify exactly one supported city.
        city_matches = [
            (city_id, city_name)
            for city_id, (
                city_name,
                city_geometry,
            ) in self._cities.items()
            if city_geometry.contains(point)
        ]

        if not city_matches:
            raise UnsupportedLocationError(
                "Coordinates are outside supported cities"
            )

        if len(city_matches) > 1:
            raise AmbiguousLocationError(
                "Coordinates match multiple cities"
            )

        city_id, city_name = city_matches[0]

        # Identify a verified area within the city.
        area_matches = [
            assignment
            for area_city_id, geometry, assignment
            in self._areas
            if area_city_id == city_id
            and geometry.contains(point)
        ]

        if len(area_matches) > 1:
            raise AmbiguousLocationError(
                "Coordinates match multiple areas"
            )

        if len(area_matches) == 1:
            return area_matches[0]

        # City known, area unknown.
        return GeographicAssignment(
            city_id=city_id,
            city_name=city_name,
            area_id=None,
            area_name=None,
        )


# ============================================================
# LOCATIONIQ + OPTIONAL GEOJSON GEOGRAPHIC ASSIGNMENT
# ============================================================

class LocationIQGeographicAssignmentService:
    """
    Identify a report's city using LocationIQ Reverse Geocoding.

    If verified GeoJSON boundaries are available, they may
    additionally provide accurate area assignments.

    Rules:

    - Only accept locations in Jordan.
    - Never infer a city from governorate/state alone.
    - Normalize known city aliases into stable city IDs.
    - Keep area fields null unless verified.
    - Reject ambiguous or unsupported assignments.
    - Fall back to GeoJSON when LocationIQ is unavailable
      and a verified polygon assignment exists.

    The original GeographicAssignmentService remains
    available for existing GeoJSON-only integrations.
    """

    # --------------------------------------------------------
    # Supported city aliases
    # --------------------------------------------------------

    _CITY_ALIASES = {
        "amman": ("amman", "عمّان"),
        "irbid": ("irbid", "إربد"),
        "zarqa": ("zarqa", "الزرقاء"),
        "az zarqa": ("zarqa", "الزرقاء"),
        "al zarqa": ("zarqa", "الزرقاء"),

        "salt": ("salt", "السلط"),
        "al salt": ("salt", "السلط"),

        "madaba": ("madaba", "مادبا"),

        "mafraq": ("mafraq", "المفرق"),
        "al mafraq": ("mafraq", "المفرق"),

        "jerash": ("jerash", "جرش"),
        "jarash": ("jerash", "جرش"),

        "ajloun": ("ajloun", "عجلون"),
        "ajlun": ("ajloun", "عجلون"),

        "karak": ("karak", "الكرك"),
        "al karak": ("karak", "الكرك"),

        "tafilah": ("tafilah", "الطفيلة"),
        "tafila": ("tafilah", "الطفيلة"),
        "at tafila": ("tafilah", "الطفيلة"),
        "at tafilah": ("tafilah", "الطفيلة"),

        "maan": ("maan", "معان"),
        "ma an": ("maan", "معان"),

        "aqaba": ("aqaba", "العقبة"),
        "al aqaba": ("aqaba", "العقبة"),
    }

    # --------------------------------------------------------
    # Initialize service
    # --------------------------------------------------------

    def __init__(
        self,
        geojson_path: str | Path | None = None,
        *,
        api_key: str | None = None,
        timeout: float = 7.0,
        opener: Callable | None = None,
        use_jordan_areas: bool = False,
    ):

        self.api_key = (
            api_key
            or os.environ.get(
                "LOCATIONIQ_API_KEY",
                "",
            )
        )

        if not self.api_key:
            raise GeographicConfigurationError(
                "LOCATIONIQ_API_KEY is required "
                "for LocationIQ lookups"
            )

        if (
            not isinstance(timeout, (int, float))
            or isinstance(timeout, bool)
            or not math.isfinite(timeout)
            or timeout <= 0
        ):
            raise GeographicConfigurationError(
                "LocationIQ timeout must be positive"
            )

        self.use_jordan_areas = use_jordan_areas
        self.timeout = timeout
        self._opener = opener or urlopen

        # Optional verified GeoJSON.
        self._polygons = None

        if geojson_path is not None:
            path = Path(geojson_path)

            if path.is_file():
                self._polygons = GeographicAssignmentService(
                    path
                )

    # --------------------------------------------------------
    # Normalize geographic names
    # --------------------------------------------------------

    @staticmethod
    def _normalize(name: str) -> str:

        name = unicodedata.normalize(
            "NFKD",
            name,
        )

        name = "".join(
            char
            for char in name
            if not unicodedata.combining(char)
        )

        normalized = "".join(
            char.lower()
            if char.isalnum()
            else " "
            for char in name
        )

        return " ".join(
            normalized.split()
        )

    # --------------------------------------------------------
    # Validate GPS coordinates
    # --------------------------------------------------------

    @staticmethod
    def _validate_coordinates(
        latitude: float,
        longitude: float,
    ) -> None:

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

    # --------------------------------------------------------
    # Request LocationIQ Reverse Geocoding
    # --------------------------------------------------------

    def _lookup(
        self,
        latitude: float,
        longitude: float,
    ) -> dict:

        params = urlencode({
            "key": self.api_key,
            "lat": latitude,
            "lon": longitude,
            "format": "json",
            "addressdetails": 1,
            "accept-language": "en",
        })

        url = (
            "https://us1.locationiq.com/v1/reverse?"
            + params
        )

        try:
            with self._opener(
                url,
                timeout=self.timeout,
            ) as response:
                payload = json.load(response)

        except (
            HTTPError,
            URLError,
            TimeoutError,
            OSError,
            ValueError,
        ) as exc:
            raise GeographicAssignmentError(
                "LocationIQ lookup failed"
            ) from exc

        if (
            not isinstance(payload, dict)
            or not isinstance(
                payload.get("address"),
                dict,
            )
        ):
            raise GeographicAssignmentError(
                "Invalid LocationIQ response"
            )

        return payload["address"]

    # --------------------------------------------------------
    # Resolve city and optional area
    # --------------------------------------------------------

    def resolve(
        self,
        latitude: float,
        longitude: float,
    ) -> GeographicAssignment:

        # Step 1: Validate coordinates.
        self._validate_coordinates(
            latitude,
            longitude,
        )

        polygon_assignment = None

        # Step 2: Try verified GeoJSON boundaries.
        if self._polygons is not None:
            try:
                polygon_assignment = (
                    self._polygons.resolve(
                        latitude,
                        longitude,
                    )
                )

            except UnsupportedLocationError:
                pass

        # Step 3: Query LocationIQ.
        try:
            address = self._lookup(
                latitude,
                longitude,
            )

        except GeographicAssignmentError:
            if polygon_assignment is not None:
                return polygon_assignment

            raise

        # Step 4: Verify country.
        country_code = str(
            address.get("country_code", "")
        ).lower()

        if country_code != "jo":
            raise UnsupportedLocationError(
                "LocationIQ location is not in Jordan",
                public_detail="تعذر التحقق من أن الموقع داخل الأردن عبر خدمة الخرائط.",
            )

        # Step 5: Identify city.
        #
        # Preserve city/town precedence; rural providers may return village
        # or hamlet instead. A rural field requires a verified locality and
        # matching governorate, never a state/county-only inference.
        primary = address.get("city") or address.get("town")
        raw_city = primary or address.get("village") or address.get("hamlet")

        if (
            not isinstance(raw_city, str)
            or not raw_city.strip()
        ):
            if polygon_assignment is not None:
                return polygon_assignment

            raise UnsupportedLocationError(
                "City could not be identified",
                public_detail="تعذر تحديد اسم المدينة أو البلدة من خدمة الخرائط. لم يتم حفظ البلاغ.",
            )

        # Step 6: Normalize city name.
        normalized_city = self._normalize(
            raw_city
        )

        city = self._CITY_ALIASES.get(normalized_city) if primary else None

        if city is None and primary:
            # Providers can return Arabic even when English was requested.
            # Match only the exact normalized name of a registered city.
            arabic_aliases = {
                self._normalize(entry[1]): entry
                for entry in self._CITY_ALIASES.values()
            }
            city = arabic_aliases.get(normalized_city)

        if city is None:
            matches = locality_city_ids(raw_city, address.get("state"), self._normalize)
            if len(matches) > 1:
                raise AmbiguousLocationError("Locality matches multiple registered cities")
            if matches:
                city = self._CITY_ALIASES[next(iter(matches))]

        if city is None:
            if polygon_assignment is not None:
                return polygon_assignment

            raise UnsupportedLocationError(
                "City is not yet configured "
                "in the RASAD city registry",
                public_detail=(
                    "لم يتم التعرف على المدينة أو البلدة التي أعادتها خدمة الخرائط: "
                    + normalized_city[:80]
                    + ". لم يتم حفظ البلاغ."
                ),
            )

        city_id, city_name = city
        states = governorate_city_ids(address.get("state"), self._normalize)
        if states and states != {city_id}:
            raise AmbiguousLocationError("LocationIQ locality and governorate disagree")

        # Step 7: Prefer verified polygon area data
        # when it agrees with the LocationIQ city.
        if polygon_assignment is not None:

            if polygon_assignment.city_id != city_id:
                raise AmbiguousLocationError(
                    "LocationIQ and GeoJSON disagree "
                    "on the city"
                )

            if polygon_assignment.area_id or not self.use_jordan_areas:
                return polygon_assignment

        # Only enrich an independently verified city. An ADM3 polygon is
        # never a fallback for a failed or ambiguous LocationIQ decision.
        area = None
        if self.use_jordan_areas:
            try:
                area = area_at(city_id, latitude, longitude)
            except (OSError, ValueError, KeyError, TypeError) as exc:
                raise GeographicConfigurationError("Invalid area data") from exc
        return GeographicAssignment(
            city_id=city_id,
            city_name=city_name,
            area_id=area[0] if area else None,
            area_name=area[1] if area else None,
        )

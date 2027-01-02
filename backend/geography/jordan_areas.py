"""Statistics only. Never infer a municipality or authorize an employee here."""
import json
import math
from functools import lru_cache
from pathlib import Path

from shapely.geometry import Point, shape
from shapely.strtree import STRtree

DATA = Path(__file__).with_name("jordan_adm3.geojson")
CITY_KEYS = {
    "11": "amman", "12": "salt", "13": "zarqa", "14": "madaba",
    "21": "irbid", "22": "mafraq", "23": "jerash", "24": "ajloun",
    "31": "karak", "32": "tafilah", "33": "maan", "34": "aqaba",
}


@lru_cache(maxsize=1)
def _index():
    features = json.loads(DATA.read_text(encoding="utf-8"))["features"]
    geometries, labels = [], []
    seen = set()
    for feature in features:
        props = feature["properties"]
        code = props["areaId"]
        geometry = shape(feature["geometry"])
        if (code in seen or not code.startswith("JO") or len(code) != 7
                or CITY_KEYS.get(code[2:4]) != props["cityKey"]
                or not props["areaName"].strip()
                or geometry.geom_type not in {"Polygon", "MultiPolygon"}
                or geometry.is_empty or not geometry.is_valid):
            raise ValueError("Invalid Jordan area dataset")
        seen.add(code)
        geometries.append(geometry)
        labels.append((props["cityKey"], code, props["areaName"]))
    if len(seen) != 89 or {item[0] for item in labels} != set(CITY_KEYS.values()):
        raise ValueError("Incomplete Jordan area dataset")
    return STRtree(geometries), tuple(labels)


def valid_coordinates(latitude, longitude):
    return all(type(n) in (float, int) and -limit <= n <= limit and math.isfinite(n)
               for n, limit in ((latitude, 90), (longitude, 180)))


def area_at(city_id, latitude, longitude):
    """Require one strict interior match in the already assigned city's governorate."""
    if not valid_coordinates(latitude, longitude):
        return None
    tree, labels = _index()
    hits = tree.query(Point(longitude, latitude), predicate="within")
    if len(hits) != 1:
        return None
    expected, code, name = labels[hits[0]]
    return (code, name) if city_id == expected else None

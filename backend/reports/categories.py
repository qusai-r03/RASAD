"""Shared keys for new report and review writes, plus historical reads."""
from typing import Literal, get_args

ReportCategory = Literal["pothole", "garbage", "damaged_sidewalk", "stray_dogs"]
VALID_CATEGORIES = frozenset(get_args(ReportCategory))
READABLE_CATEGORIES = VALID_CATEGORIES | {"street_light", "water_leak"}

from typing import Literal

from pydantic import BaseModel, ConfigDict, Field


Category = Literal["pothole", "garbage", "damaged_sidewalk", "stray_dogs", "unknown"]
Severity = Literal["low", "medium", "high", "unknown"]


class ModelPrediction(BaseModel):
    """Untrusted provider output, validated before application use."""

    model_config = ConfigDict(extra="forbid", strict=True)

    category: Category
    confidence: float = Field(ge=0, le=1, allow_inf_nan=False)
    severity: Severity
    explanation: str = Field(min_length=1, max_length=500)


class GeminiResponseSchema(BaseModel):
    """Provider-facing schema matching the successful standalone smoke test."""

    category: Category
    confidence: float = Field(ge=0, le=1)
    severity: Severity
    explanation: str

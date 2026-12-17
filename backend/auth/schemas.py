from datetime import date
import re

from pydantic import BaseModel, ConfigDict, Field, field_validator


class CitizenRegistrationRequest(BaseModel):
    model_config = ConfigDict(extra="forbid", strict=True)

    firstName: str = Field(min_length=1, max_length=100)
    lastName: str = Field(min_length=1, max_length=100)
    dateOfBirth: str
    nationalId: str = Field(pattern=r"^[0-9]{10}$")

    @field_validator("firstName", "lastName")
    @classmethod
    def normalize_name(cls, value: str) -> str:
        normalized = " ".join(value.split())

        if not normalized:
            raise ValueError("Name is required")

        return normalized

    @field_validator("dateOfBirth")
    @classmethod
    def validate_birth_date(cls, value: str) -> str:
        if not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", value):
            raise ValueError("Invalid date format")

        parsed = date.fromisoformat(value)

        if parsed >= date.today():
            raise ValueError("Invalid birth date")

        return parsed.isoformat()


class CompleteCitizenRegistrationRequest(CitizenRegistrationRequest):
    phoneNumber: str = Field(
        pattern=r"^[+][1-9][0-9]{7,14}$"
    )


class GovernmentVerificationResponse(BaseModel):
    verified: bool
    message: str

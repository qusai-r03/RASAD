from datetime import datetime, timezone

from fastapi import APIRouter, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.routing import APIRoute
from firebase_admin import auth, firestore
from google.cloud.firestore_v1.base_query import FieldFilter

from backend.auth.schemas import (
    CitizenRegistrationRequest,
    CompleteCitizenRegistrationRequest,
    GovernmentVerificationResponse,
)
from backend.auth.government_service import verify_government_citizen
from backend.auth.registration_recovery import (
    registration_already_completed,
)
from backend.auth.registration_store import (
    RegistrationConflict,
    register_citizen,
)


class RegistrationRoute(APIRoute):
    def get_route_handler(self):
        handler = super().get_route_handler()

        async def protected_handler(request):
            try:
                return await handler(request)
            except RequestValidationError:
                raise HTTPException(
                    status_code=422,
                    detail="Invalid registration request",
                ) from None

        return protected_handler


router = APIRouter(
    route_class=RegistrationRoute,
    prefix="/auth",
    tags=["Authentication"],
)


def national_id_already_registered(national_id: str) -> bool:
    db = firestore.client()

    for collection_name in ("citizens", "employees"):
        matches = (
            db.collection(collection_name)
            .where(
                filter=FieldFilter(
                    "nationalId",
                    "==",
                    national_id,
                )
            )
            .limit(1)
            .stream()
        )

        if next(matches, None) is not None:
            return True

    return False


@router.post(
    "/verify-citizen",
    response_model=GovernmentVerificationResponse,
)
def verify_citizen(data: CitizenRegistrationRequest):
    try:
        verified = verify_government_citizen(
            national_id=data.nationalId,
            first_name=data.firstName,
            last_name=data.lastName,
            date_of_birth=data.dateOfBirth,
        )

        registered = national_id_already_registered(
            data.nationalId
        )

    except Exception:
        raise HTTPException(
            status_code=503,
            detail="Registration verification unavailable",
        ) from None

    if not verified or registered:
        raise HTTPException(
            status_code=400,
            detail="Registration details could not be verified",
        )

    return {
        "verified": True,
        "message": "Government information matched",
    }


@router.post("/complete-citizen")
def complete_citizen_registration(
    data: CompleteCitizenRegistrationRequest,
    authorization: str = Header(...),
):

    # Require a Firebase ID token.
    if not authorization.startswith("Bearer "):
        raise HTTPException(
            status_code=401,
            detail="Invalid authorization",
        )

    token = authorization.removeprefix("Bearer ").strip()

    try:
        decoded = auth.verify_id_token(
            token,
            check_revoked=True,
        )

        uid = decoded["uid"]
        firebase_user = auth.get_user(uid)

    except Exception:
        raise HTTPException(
            status_code=401,
            detail="Invalid Firebase token",
        )

    # Require recent Firebase phone authentication.
    firebase_data = decoded.get("firebase", {})

    if firebase_data.get("sign_in_provider") != "phone":
        raise HTTPException(
            status_code=403,
            detail="Phone verification required",
        )

    authentication_time = decoded.get("auth_time", 0)

    current_time = datetime.now(
        timezone.utc
    ).timestamp()

    if current_time - authentication_time > 600:
        raise HTTPException(
            status_code=403,
            detail="Recent phone verification required",
        )

    # Check that the verified phone belongs to the user.
    if firebase_user.phone_number != data.phoneNumber:
        raise HTTPException(
            status_code=403,
            detail="Verified phone number does not match",
        )

    # Validate National ID format.
    if (
        not data.nationalId.isdigit()
        or len(data.nationalId) != 10
    ):
        raise HTTPException(
            status_code=400,
            detail="Invalid National ID",
        )

    # Verify the Firebase login identifier.
    expected_email = (
        f"{data.nationalId}@rasd.invalid"
    )

    if firebase_user.email != expected_email:
        raise HTTPException(
            status_code=403,
            detail="National ID login credential not linked",
        )

    # Verify citizen identity against the government database.
    verified = verify_government_citizen(
        national_id=data.nationalId,
        first_name=data.firstName.strip(),
        last_name=data.lastName.strip(),
        date_of_birth=data.dateOfBirth,
    )

    if not verified:
        raise HTTPException(
            status_code=400,
            detail="Government identity verification failed",
        )

    try:
        register_citizen(
            firestore.client(),
            uid,
            data,
        )

    except RegistrationConflict:
        try:
            completed = registration_already_completed(
                firestore.client(),
                uid,
                data,
            )
        except Exception:
            raise HTTPException(
                status_code=503,
                detail="Registration service unavailable",
            ) from None

        if completed is not True:
            raise HTTPException(
                status_code=409,
                detail="Registration could not be completed",
            ) from None

    except Exception:
        raise HTTPException(
            status_code=503,
            detail="Registration service unavailable",
        ) from None

    return {
        "success": True,
        "uid": uid,
        "role": "citizen",
        "message": "Citizen account created successfully",
    }
import logging
from datetime import datetime, timezone

from pydantic import SecretStr, Field, field_validator
from google.api_core.exceptions import AlreadyExists, FailedPrecondition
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
from backend.auth.registration_authorization import (
    InvalidRegistrationAuthorization,
    authorization_reference,
    create_authorization,
)
from fastapi import Response

from backend.auth.registration_store import (
    RegistrationConflict,
    phone_variants,
    register_citizen,
)


_registration_log = logging.getLogger("uvicorn.error")


def _registration_result(route, status, failure=None):
    # Never log a URL, body, exception message, token or identity. Only
    # collect locations inside this module, even for suppressed SDK errors.
    location = "handler"
    cause = "none"
    if failure is not None:
        error = failure
        for _ in range(5):
            frame = error.__traceback__
            while frame is not None:
                if frame.tb_frame.f_globals is globals():
                    location = f"{frame.tb_frame.f_code.co_name}:{frame.tb_lineno}"
                frame = frame.tb_next
            cause = type(error).__name__
            if error.__context__ is None:
                break
            error = error.__context__
    _registration_log.info(
        "RASD_REG route=%s status=%s at=%s cause=%s",
        route, status, location, cause,
    )


class RegistrationRoute(APIRoute):
    def get_route_handler(self):
        handler = super().get_route_handler()

        async def protected_handler(request):
            try:
                result = await handler(request)
            except RequestValidationError as exc:
                _registration_result(self.path, 422, exc)
                raise HTTPException(
                    status_code=422,
                    detail="Invalid registration request",
                ) from None

            except HTTPException as exc:
                _registration_result(self.path, exc.status_code, exc)
                raise
            except Exception as exc:
                _registration_result(self.path, 500, exc)
                raise

            _registration_result(self.path, result.status_code)
            return result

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


class LinkCitizenRequest(CompleteCitizenRegistrationRequest):
    password: SecretStr = Field(repr=False)

    @field_validator("password")
    @classmethod
    def check_password(cls, value):
        raw = value.get_secret_value()
        if not 8 <= len(raw) <= 128 or not raw.strip():
            raise ValueError("Invalid password")
        return value


def _conflict():
    raise HTTPException(status_code=409, detail="Registration unavailable")


def _check_unlinked(user, phone):
    if (
        user.disabled or user.email is not None or user.custom_claims
        or user.phone_number != phone
        or [item.provider_id for item in user.provider_data] != ["phone"]
    ):
        _conflict()


def _claim_link(db, lock, created, now, pending):
    """Only one worker may claim an eligible, still-unlinked identity."""
    if pending:
        try:
            lock.create({"startedAt": firestore.SERVER_TIMESTAMP, "state": "writing"})
            return
        except AlreadyExists:
            _registration_log.info("RASD_REG stage=claim cause=AlreadyExists")

    snapshot = lock.get()
    record = snapshot.to_dict() if snapshot.exists else None
    if not isinstance(record, dict):
        _conflict()
    started = record.get("startedAt")
    if not isinstance(started, datetime) or not snapshot.update_time:
        _conflict()

    # Older builds created this server-owned marker before updating Auth.
    # Only reclaim a legacy lock after a cooldown and a new phone sign-in.
    legacy = set(record) == {"startedAt"}
    if legacy:
        if now - started.timestamp() < 600:
            _conflict()
    elif record.get("state") != "rejected":
        # Unknown outcome (including network timeouts): fail closed.
        _conflict()
    if not pending and not 0 <= started.timestamp() - created <= 300:
        _conflict()

    try:
        lock.update(
            {"state": "writing"},
            option=db.write_option(last_update_time=snapshot.update_time),
        )
    except FailedPrecondition:
        _conflict()


def _link_error(exc):
    # Only emit fixed provider codes, never messages, headers or request data.
    response = getattr(exc, "http_response", None)
    status = getattr(response, "status_code", None)
    reason = "UNKNOWN"
    allowed = {
        "PERMISSION_DENIED", "INSUFFICIENT_PERMISSION", "UNAUTHENTICATED",
        "INVALID_ARGUMENT", "OPERATION_NOT_ALLOWED", "INVALID_EMAIL",
        "EMAIL_EXISTS", "WEAK_PASSWORD", "PASSWORD_DOES_NOT_MEET_REQUIREMENTS",
        "USER_NOT_FOUND", "PROJECT_NOT_FOUND", "CONFIGURATION_NOT_FOUND",
        "SERVICE_DISABLED", "ACCESS_TOKEN_SCOPE_INSUFFICIENT", "IAM_PERMISSION_DENIED",
        "TOO_MANY_ATTEMPTS_TRY_LATER", "QUOTA_EXCEEDED", "RESOURCE_EXHAUSTED",
        "INVALID_PASSWORD", "INVALID_LOCAL_ID", "INVALID_PHONE_NUMBER",
    }
    if response is not None:
        try:
            error = response.json()["error"]
            codes = [error.get("status"), error.get("message", "").split(" ")[0]]
            codes.extend(d.get("reason") for d in error.get("details", []) if isinstance(d, dict))
            for code in codes:
                if isinstance(code, str) and code in allowed:
                    reason = code
        except (ValueError, KeyError, TypeError, AttributeError):
            pass
    _registration_log.warning(
        "RASD_REG stage=admin_update firebase_http=%s reason=%s sdk=%s",
        status if type(status) is int else "unknown", reason, type(exc).__name__,
    )
    return status


def _link_unregistered(db, uid, user, data, password):
    """Only provision a recently created phone identity or a pending signup."""
    _check_unlinked(user, data.phoneNumber)
    created = user.user_metadata.creation_timestamp / 1000
    now = datetime.now(timezone.utc).timestamp()
    age = now - created
    if not 0 <= age <= 7 * 86400:
        _conflict()
    pending = age <= 300
    if age > 300:
        # Previous versions wrote this server-only marker before linking.
        # It is evidence of an interrupted flow, never an OTP substitute.
        prior = authorization_reference(db, uid).get().to_dict() or {}
        issued = prior.get("issuedAt")
        if prior and (
            prior.get("purpose") != "citizen-registration"
            or prior.get("consumed") is not False
            or not isinstance(issued, datetime)
            or not 0 <= issued.timestamp() - created <= 300
        ):
            _conflict()

        pending = bool(prior)

    for name in ("citizens", "employees"):
        matches = db.collection(name).where(
            filter=FieldFilter("phoneNumber", "in", list(phone_variants(data.phoneNumber)))
        ).limit(1).stream()
        if next(matches, None) is not None:
            _conflict()

    # Firestore create is exclusive across workers. Never retry a credential
    # write with an uncertain outcome. A linked user can finish via reauth.
    lock = db.collection("_registrationLocks").document(
        "link-" + authorization_reference(db, uid).id
    )
    _claim_link(db, lock, created, now, pending)

    try:
        current = auth.get_user(uid)
    except Exception:
        lock.update({"state": "rejected"})
        raise
    try:
        _check_unlinked(current, data.phoneNumber)
        if current.user_metadata.creation_timestamp != user.user_metadata.creation_timestamp:
            _conflict()
        email = f"{data.nationalId}@rasd.invalid"
        linked = auth.update_user(
            uid, email=email, password=password.get_secret_value(),
            email_verified=False,
        )
    except auth.EmailAlreadyExistsError:
        lock.update({"state": "rejected"})
        _conflict()
    except HTTPException:
        raise
    except Exception as exc:
        status = _link_error(exc)
        # A returned client rejection is distinct from a lost response.
        # A retry still needs OTP, government checks and a fresh Auth read.
        if status in (400, 401, 403, 422, 429):
            lock.update({"state": "rejected"})
        raise
    if linked.uid != uid or linked.phone_number != data.phoneNumber or linked.email != email:
        _conflict()


@router.post("/link-citizen")
def link_citizen(
    data: LinkCitizenRequest,
    response: Response,
    authorization: str = Header(...),
):
    identity = CompleteCitizenRegistrationRequest(
        **data.model_dump(exclude={"password"})
    )
    return _authorize(identity, response, authorization, data.password)


@router.post("/authorize-citizen")
def authorize_citizen(
    data: CompleteCitizenRegistrationRequest,
    response: Response,
    authorization: str = Header(...),
):
    return _authorize(data, response, authorization)


def _authorize(data, response, authorization, password=None):
    response.headers["Cache-Control"] = "no-store"
    response.headers["Pragma"] = "no-cache"

    if not authorization.startswith("Bearer "):
        raise HTTPException(
            status_code=401,
            detail="Invalid authorization",
        )

    token = authorization.removeprefix("Bearer ").strip()

    if not token or any(char.isspace() for char in token):
        raise HTTPException(
            status_code=401,
            detail="Invalid authorization",
        )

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
        ) from None

    provider = decoded.get("firebase", {}).get(
        "sign_in_provider"
    )

    if provider != "phone":
        raise HTTPException(
            status_code=403,
            detail="Phone verification required",
        )

    auth_time = decoded.get("auth_time")
    now = datetime.now(timezone.utc).timestamp()

    if (
        type(auth_time) not in (int, float)
        or not 0 <= now - auth_time <= 300
    ):
        raise HTTPException(
            status_code=403,
            detail="Recent phone verification required",
        )

    if (
        firebase_user.phone_number != data.phoneNumber
        or decoded.get("phone_number") != data.phoneNumber
    ):
        raise HTTPException(
            status_code=403,
            detail="Verified phone number does not match",
        )

    expected_email = f"{data.nationalId}@rasd.invalid"

    if firebase_user.email not in (None, expected_email):
        raise HTTPException(
            status_code=403,
            detail="Registration identity mismatch",
        )

    try:
        verified = verify_government_citizen(
            national_id=data.nationalId,
            first_name=data.firstName,
            last_name=data.lastName,
            date_of_birth=data.dateOfBirth,
        )

        if not verified:
            raise HTTPException(
                status_code=400,
                detail="Registration details could not be verified",
            )

        db = firestore.client()

        citizen = db.collection("citizens").document(uid).get()
        employee = db.collection("employees").document(uid).get()

        if (
            citizen.exists
            or employee.exists
            or national_id_already_registered(data.nationalId)
        ):
            raise HTTPException(
                status_code=409,
                detail="Registration could not be authorized",
            )

        if password is not None:
            _link_unregistered(db, uid, firebase_user, data, password)

        registration_token, record = create_authorization(
            uid,
            data,
        )

        authorization_reference(db, uid).set(record)

    except HTTPException:
        raise

    except Exception:
        raise HTTPException(
            status_code=503,
            detail="Registration service unavailable",
        ) from None

    return {
        "authorized": True,
        "registrationAuthorization": registration_token,
        "expiresIn": 300,
    }


@router.post("/complete-citizen")
def complete_citizen_registration(
    data: CompleteCitizenRegistrationRequest,
    authorization: str = Header(...),
    registration_authorization: str | None = Header(
        default=None,
        alias="X-Registration-Authorization",
    ),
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

    firebase_data = decoded.get("firebase", {})
    provider = firebase_data.get("sign_in_provider")

    if registration_authorization is not None:
        if provider not in ("password", "phone"):
            raise HTTPException(
                status_code=403,
                detail="Unsupported authentication provider",
            )

        if (
            len(registration_authorization) != 43
            or not registration_authorization.isascii()
            or not all(
                char.isalnum() or char in "-_"
                for char in registration_authorization
            )
        ):
            raise HTTPException(
                status_code=403,
                detail="Invalid registration authorization",
            )

    else:
        # Preserve the original recent phone authentication flow.
        if provider != "phone":
            raise HTTPException(
                status_code=403,
                detail="Phone verification required",
            )

        authentication_time = decoded.get("auth_time")
        current_time = datetime.now(timezone.utc).timestamp()

        if (
            type(authentication_time) not in (int, float)
            or not 0 <= current_time - authentication_time <= 600
        ):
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
        if registration_authorization is None:
            register_citizen(
                firestore.client(),
                uid,
                data,
            )
        else:
            register_citizen(
                firestore.client(),
                uid,
                data,
                registration_token=registration_authorization,
            )

    except InvalidRegistrationAuthorization:
        raise HTTPException(
            status_code=403,
            detail="Invalid or expired registration authorization",
        ) from None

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

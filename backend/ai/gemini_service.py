import os
import logging

from google import genai
from google.genai import types
from pydantic import ValidationError

from backend.ai.prompts import classification_prompt
from backend.ai.schemas import GeminiResponseSchema, ModelPrediction


log = logging.getLogger(__name__)

DEFAULT_MODEL = "gemini-3.5-flash-lite"
SUPPORTED_MIME_TYPES = frozenset({"image/jpeg", "image/png", "image/webp"})
MAX_IMAGE_BYTES = 5 * 1024 * 1024


class AIConfigurationError(RuntimeError):
    """Provider configuration is missing."""


class AIProviderError(RuntimeError):
    """Provider call failed or returned invalid output."""


class AIProviderQuotaError(AIProviderError):
    """Provider quota exhausted."""


class AIProviderTimeoutError(AIProviderError):
    """Provider request timed out."""


class AIProviderUnavailableError(AIProviderError):
    """Provider temporarily unavailable."""


def predict_image(image_bytes: bytes, mime_type: str) -> ModelPrediction:
    """Classify a previously content-validated image.

    Only the caller may authorize an external image transfer. This service
    does not authenticate users, persist reports or expose an HTTP endpoint.
    The API layer must validate decoded image content before calling it.
    """
    if mime_type not in SUPPORTED_MIME_TYPES:
        raise ValueError("Unsupported image MIME type")
    if not isinstance(image_bytes, bytes) or not 0 < len(image_bytes) <= MAX_IMAGE_BYTES:
        raise ValueError("Invalid image size")

    key = os.getenv("GEMINI_API_KEY", "").strip()
    if not key:
        raise AIConfigurationError("Gemini API key is not configured")

    model = os.getenv("RASD_GEMINI_MODEL", DEFAULT_MODEL).strip()
    if not model:
        raise AIConfigurationError("Gemini model is not configured")

    try:
        prompt = classification_prompt(os.getenv("RASD_AI_PROMPT_VERSION", "v1"))
    except KeyError:
        raise AIConfigurationError("Invalid prompt version") from None

    try:
        with genai.Client(
            api_key=key,
            http_options=types.HttpOptions(
                timeout=20000,
                retry_options=types.HttpRetryOptions(attempts=1),
            ),
        ) as client:
            response = client.models.generate_content(
                model=model,
                contents=[
                    prompt,
                    types.Part.from_bytes(data=image_bytes, mime_type=mime_type),
                ],
                config=types.GenerateContentConfig(
                    response_mime_type="application/json",
                    response_schema=GeminiResponseSchema,
                    max_output_tokens=1024,
                ),
            )
            raw = response.text
    except Exception as exc:
        # Log only safe diagnostics, never exception text or provider payloads.
        code = getattr(exc, "code", None)
        log.warning("Gemini request failed: type=%s status=%s", type(exc).__name__,
                    code if type(code) is int else "unknown")
        if code == 429:
            raise AIProviderQuotaError("AI provider quota reached") from None
        if isinstance(exc, TimeoutError) or type(exc).__name__ in {"TimeoutException", "ReadTimeout", "WriteTimeout", "ConnectTimeout", "PoolTimeout"} or code in (408, 504):
            raise AIProviderTimeoutError("AI provider timed out") from None
        if code in (500, 502, 503):
            raise AIProviderUnavailableError("AI provider unavailable") from None
        raise AIProviderError("AI provider request failed") from None

    if not isinstance(raw, str) or not raw.strip():
        log.warning("Gemini response empty")
        raise AIProviderError("AI provider returned no prediction")

    try:
        return ModelPrediction.model_validate_json(raw)
    except ValidationError as exc:
        log.warning("Gemini response schema rejected: error_count=%d", exc.error_count())
        raise AIProviderError("AI provider returned an invalid prediction") from None


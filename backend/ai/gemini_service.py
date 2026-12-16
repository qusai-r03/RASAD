import os

from google import genai
from google.genai import types
from pydantic import ValidationError

from backend.ai.prompts import CLASSIFICATION_PROMPT
from backend.ai.schemas import ModelPrediction


DEFAULT_MODEL = "gemini-3.5-flash-lite"
SUPPORTED_MIME_TYPES = frozenset({"image/jpeg", "image/png", "image/webp"})
MAX_IMAGE_BYTES = 5 * 1024 * 1024


class AIConfigurationError(RuntimeError):
    """Provider configuration is missing."""


class AIProviderError(RuntimeError):
    """Provider call failed or returned invalid output."""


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
        with genai.Client(
            api_key=key,
            http_options=types.HttpOptions(timeout=20000),
        ) as client:
            response = client.models.generate_content(
                model=model,
                contents=[
                    CLASSIFICATION_PROMPT,
                    types.Part.from_bytes(data=image_bytes, mime_type=mime_type),
                ],
                config=types.GenerateContentConfig(
                    response_mime_type="application/json",
                    response_schema=ModelPrediction,
                    max_output_tokens=1024,
                ),
            )
            raw = response.text
    except Exception:
        # Never expose provider exception messages: they may contain credentials.
        raise AIProviderError("AI provider request failed") from None

    if not isinstance(raw, str) or not raw.strip():
        raise AIProviderError("AI provider returned no prediction")

    try:
        return ModelPrediction.model_validate_json(raw)
    except ValidationError:
        raise AIProviderError("AI provider returned an invalid prediction") from None

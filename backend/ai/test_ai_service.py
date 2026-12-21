import json
import os
import unittest
from unittest.mock import patch

from backend.ai.gemini_service import (
    AIConfigurationError,
    AIProviderError,
    AIProviderQuotaError,
    AIProviderTimeoutError,
    AIProviderUnavailableError,
    DEFAULT_MODEL,
    predict_image,
)
from backend.ai.schemas import GeminiResponseSchema, ModelPrediction
from pydantic import ValidationError


VALID = dict(category="pothole", confidence=0.95, severity="medium",
             explanation="Visible road depression.")


class PredictionSchemaTests(unittest.TestCase):
    def test_valid_prediction(self):
        self.assertEqual(ModelPrediction.model_validate(VALID).category, "pothole")

    def test_all_categories(self):
        for category in ("pothole", "garbage", "damaged_sidewalk", "stray_dogs", "unknown"):
            with self.subTest(category=category):
                self.assertEqual(ModelPrediction.model_validate(
                    {**VALID, "category": category}).category, category)

    def test_invalid_output(self):
        for changes in ({"category": "street_light"}, {"confidence": -1},
                        {"confidence": 1.1}, {"confidence": "0.9"},
                        {"confidence": True}, {"confidence": float("nan")},
                        {"severity": "critical"}, {"explanation": ""},
                        {"explanation": "a" * 501}, {"extra": "unexpected"}):
            with self.subTest(changes=changes), self.assertRaises(ValidationError):
                ModelPrediction.model_validate({**VALID, **changes})


class GeminiServiceTests(unittest.TestCase):
    def setUp(self):
        env = patch.dict(os.environ, {"GEMINI_API_KEY": "test-only"}, clear=True)
        env.start()
        self.addCleanup(env.stop)
        client = patch("backend.ai.gemini_service.genai.Client")
        self.client = client.start()
        self.addCleanup(client.stop)
        self.generate = self.client.return_value.__enter__.return_value.models.generate_content
        self.generate.return_value.text = json.dumps(VALID)

    def test_single_attempt_and_prompt_version(self):
        from backend.ai.prompts import CLASSIFICATION_PROMPT, EVIDENCE_PROMPT
        predict_image(b"mock image", "image/png")
        options = self.client.call_args.kwargs["http_options"]
        self.assertEqual(options.timeout, 20000)
        self.assertEqual(options.retry_options.attempts, 1)
        self.assertEqual(self.generate.call_args.kwargs["contents"][0], CLASSIFICATION_PROMPT)
        with patch.dict(os.environ, {"RASD_AI_PROMPT_VERSION": "v2"}):
            predict_image(b"mock image", "image/png")
        self.assertEqual(self.generate.call_args.kwargs["contents"][0], EVIDENCE_PROMPT)
        with patch.dict(os.environ, {"RASD_AI_PROMPT_VERSION": "invalid"}):
            with self.assertRaises(AIConfigurationError):
                predict_image(b"mock image", "image/png")
        self.assertEqual(self.generate.call_count, 2)

    def test_provider_response(self):
        result = predict_image(b"mock image", "image/png")
        self.assertEqual(result.confidence, 0.95)
        self.assertEqual(self.generate.call_args.kwargs["model"], DEFAULT_MODEL)
        self.generate.assert_called_once()

    def test_provider_schema_is_separate_from_strict_validation(self):
        predict_image(b"mock image", "image/png")
        schema = GeminiResponseSchema.model_json_schema()
        self.assertNotIn("additionalProperties", schema)
        self.assertNotIn("minLength", schema["properties"]["explanation"])
        self.assertNotIn("maxLength", schema["properties"]["explanation"])
        config = self.generate.call_args.kwargs["config"]
        self.assertIsNotNone(config.response_schema)
        for invalid in ({**VALID, "extra": "unexpected"},
                        {**VALID, "explanation": "x" * 501}):
            self.generate.return_value.text = json.dumps(invalid)
            with self.assertRaises(AIProviderError):
                predict_image(b"mock image", "image/png")

    def test_configurable_model(self):
        with patch.dict(os.environ, {"RASD_GEMINI_MODEL": "test-model"}):
            predict_image(b"mock image", "image/png")
        self.assertEqual(self.generate.call_args.kwargs["model"], "test-model")

    def test_missing_key(self):
        with patch.dict(os.environ, {}, clear=True):
            with self.assertRaises(AIConfigurationError):
                predict_image(b"mock image", "image/png")
        self.client.assert_not_called()

    def test_invalid_input(self):
        for data, mime in ((b"", "image/png"), (b"x", "text/plain"),
                           (b"x" * (5 * 1024 * 1024 + 1), "image/png")):
            with self.subTest(mime=mime, size=len(data)), self.assertRaises(ValueError):
                predict_image(data, mime)
        self.client.assert_not_called()

    def test_invalid_provider_output(self):
        for raw in (None, "", "not json", "{}", json.dumps({**VALID, "category": "other"})):
            with self.subTest(raw=raw):
                self.generate.return_value.text = raw
                with self.assertRaises(AIProviderError):
                    predict_image(b"mock image", "image/png")

    def test_provider_status_mapping(self):
        for status, expected in ((429, AIProviderQuotaError), (408, AIProviderTimeoutError),
                                 (504, AIProviderTimeoutError), (503, AIProviderUnavailableError),
                                 (500, AIProviderUnavailableError), (400, AIProviderError)):
            with self.subTest(status=status):
                error = RuntimeError("sensitive")
                error.code = status
                self.generate.side_effect = error
                with self.assertRaises(expected) as caught:
                    predict_image(b"mock image", "image/png")
                self.assertIs(type(caught.exception), expected)
                self.assertNotIn("sensitive", str(caught.exception))

    def test_native_timeout(self):
        self.generate.side_effect = TimeoutError("sensitive")
        with self.assertRaises(AIProviderTimeoutError):
            predict_image(b"mock image", "image/png")

    def test_provider_failure_is_sanitized(self):
        self.generate.side_effect = RuntimeError("secret test credential")
        with self.assertLogs("backend.ai.gemini_service", level="WARNING") as logs:
            with self.assertRaisesRegex(AIProviderError, "^AI provider request failed$"):
                predict_image(b"mock image", "image/png")
        self.assertNotIn("secret test credential", " ".join(logs.output))
        self.assertIn("RuntimeError", " ".join(logs.output))


if __name__ == "__main__":
    unittest.main()


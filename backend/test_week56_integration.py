"""Startup integration checks; no external calls or Firebase initialization."""
import importlib
import os
import unittest
from unittest.mock import patch

from backend import main


class IntegrationRegistrationTests(unittest.TestCase):
    def paths(self, enabled):
        try:
            with patch.dict(os.environ, {"RASD_ENABLE_HOSTED_AI": enabled}):
                app = importlib.reload(main).app
                schema = app.openapi()
                return schema
        finally:
            importlib.reload(main)

    def test_shared_routes_with_ai_disabled(self):
        paths = self.paths("false")["paths"]
        self.assertNotIn("/ai/predict", paths)
        for path in ("/health", "/reports/", "/reports/map", "/auth/session",
                     "/auth/recovery-session", "/reports/{report_id}/review"):
            self.assertIn(path, paths)

    def test_hosted_opt_in_does_not_remove_other_routes(self):
        disabled = self.paths("false")["paths"]
        enabled = self.paths("true")["paths"]
        self.assertEqual(set(enabled) - set(disabled), {"/ai/predict"})
        self.assertEqual(set(disabled) - set(enabled), set())
        self.assertIn("post", enabled["/ai/predict"])

    def test_report_reference_remains_optional_multipart(self):
        schema = self.paths("true")
        body = schema["paths"]["/reports/"]["post"]["requestBody"]
        ref = body["content"]["multipart/form-data"]["schema"]["$ref"]
        fields = schema["components"]["schemas"][ref.rsplit("/", 1)[-1]]
        self.assertIn("predictionId", fields["properties"])
        self.assertNotIn("predictionId", fields["required"])
        self.assertIn("image", fields["required"])


if __name__ == "__main__":
    unittest.main()

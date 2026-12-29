"""Local regression tests; no Firebase or external API calls."""
import os
import unittest
from unittest.mock import patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from backend.cors import allowed_origins, configure_cors


class CorsTests(unittest.TestCase):
    origin = "http://localhost:7357"

    def client(self, origins=None):
        app = FastAPI()

        @app.get("/auth/session")
        def session():
            raise HTTPException(status_code=401, detail="Authentication required")

        @app.get("/health")
        def health():
            return {"status": "ok"}

        with patch.dict(os.environ, {"RASD_CORS_ORIGINS": origins or ""}):
            configure_cors(app)
        return TestClient(app)

    def preflight(self, client, origin, method="GET", headers="authorization"):
        return client.options("/auth/session", headers={
            "Origin": origin,
            "Access-Control-Request-Method": method,
            "Access-Control-Request-Headers": headers,
        })

    def test_exact_origins(self):
        self.assertEqual(allowed_origins(
            " http://localhost:7357, http://127.0.0.1:7357,https://app.example.com,http://localhost:7357 "
        ), [self.origin, "http://127.0.0.1:7357", "https://app.example.com"])

    def test_reject_invalid_configuration(self):
        for origin in ("*", "null", "http://example.com", "https://*.example.com",
                       "https://app.example.com/path", "https://a@b",
                       "http://localhost:99999", "https://example.com?",
                       "https://example.com/", "https://a b"):
            with self.subTest(origin=origin), self.assertRaises(ValueError):
                allowed_origins(origin)

    def test_allowed_browser_preflight(self):
        with self.client(self.origin) as client:
            for method in ("GET", "POST", "PATCH", "PUT", "DELETE"):
                response = self.preflight(client, self.origin, method, "authorization,content-type")
                self.assertEqual(response.status_code, 200)
                self.assertEqual(response.headers["access-control-allow-origin"], self.origin)
                self.assertNotIn("access-control-allow-credentials", response.headers)

    def test_place_mutations_require_an_allowed_origin(self):
        with self.client(self.origin) as client:
            for method in ("PUT", "DELETE"):
                response = self.preflight(client, "http://localhost:7358", method)
                self.assertEqual(response.status_code, 400)
                self.assertNotIn("access-control-allow-origin", response.headers)

    def test_other_origins_rejected(self):
        with self.client(self.origin) as client:
            for origin in ("https://untrusted.example", "http://localhost:7358", "null"):
                response = self.preflight(client, origin)
                self.assertEqual(response.status_code, 400)
                self.assertNotIn("access-control-allow-origin", response.headers)

    def test_default_denies_browser_origins(self):
        with self.client() as client:
            response = self.preflight(client, self.origin)
            self.assertEqual(response.status_code, 400)
            self.assertNotIn("access-control-allow-origin", response.headers)

    def test_disallowed_methods_and_headers(self):
        with self.client(self.origin) as client:
            self.assertEqual(self.preflight(client, self.origin, "TRACE").status_code, 400)
            self.assertEqual(self.preflight(client, self.origin, headers="x-unapproved").status_code, 400)

    def test_cors_does_not_bypass_auth(self):
        with self.client(self.origin) as client:
            response = client.get("/auth/session", headers={"Origin": self.origin})
            self.assertEqual(response.status_code, 401)
            self.assertEqual(response.headers["access-control-allow-origin"], self.origin)

    def test_non_browser_health_unchanged(self):
        with self.client() as client:
            response = client.get("/health")
            self.assertEqual(response.json(), {"status": "ok"})
            self.assertEqual(response.status_code, 200)


if __name__ == "__main__":
    unittest.main()

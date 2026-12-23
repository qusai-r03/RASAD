import os
import unittest
from unittest.mock import MagicMock, patch
from urllib.parse import parse_qs, urlsplit

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from backend.ai.firestore_quota import QuotaDenied
from backend.reports import routing as m

BODY = dict(start_latitude=32.55, start_longitude=35.85,
            end_latitude=32.56, end_longitude=35.86)
A, B = m.Point(32.55, 35.85), m.Point(32.56, 35.86)
GEOMETRY = {"type": "LineString", "coordinates": [[35.85, 32.55], [35.86, 32.56]]}
PAYLOAD = {"code": "Ok", "routes": [{"geometry": GEOMETRY, "private": "x"}]}
RESULT = {"code": "Ok", "routes": [{"geometry": GEOMETRY}]}


class RoutingTests(unittest.TestCase):
    def setUp(self):
        app = FastAPI()
        app.include_router(m.router)
        self.http = TestClient(app)
        self.addCleanup(self.http.close)
        for target, name in [(m, "verify_employee_token"), (m.firestore, "client"),
                             (m, "authorize"), (m, "FirestoreQuota"), (m, "provider_routes")]:
            p = patch.object(target, name)
            setattr(self, name, p.start())
            self.addCleanup(p.stop)
        self.verify_employee_token.return_value = "uid"
        self.provider_routes.return_value = RESULT
        env = patch.dict(os.environ, {"RASD_ENABLE_HOSTED_ROUTING": "true",
                                    "LOCATIONIQ_API_KEY": "fake"})
        env.start()
        self.addCleanup(env.stop)

    def post(self, body=BODY):
        return self.http.post("/reports/route-check", json=body,
                                headers={"Authorization": "Bearer test"})

    def test_requires_auth(self):
        self.assertIn(self.http.post("/reports/route-check", json=BODY).status_code, (401, 403))
        self.provider_routes.assert_not_called()

    def test_disabled_and_missing_key(self):
        with patch.dict(os.environ, {"RASD_ENABLE_HOSTED_ROUTING": "false"}):
            self.assertEqual(self.post().status_code, 503)
        with patch.dict(os.environ, {"LOCATIONIQ_API_KEY": ""}):
            self.assertEqual(self.post().status_code, 503)
        self.provider_routes.assert_not_called()

    def test_inactive(self):
        self.authorize.side_effect = HTTPException(403)
        self.assertEqual(self.post().status_code, 403)
        self.FirestoreQuota.assert_not_called()
        self.provider_routes.assert_not_called()

    def test_invalid_coordinates_and_extra_fields(self):
        for body in (dict(BODY, start_latitude=True), dict(BODY, start_longitude=181),
                     dict(BODY, uid="someone"), dict(BODY, end_latitude=32.55, end_longitude=35.85),
                     dict(BODY, end_latitude=0, end_longitude=0)):
            self.assertEqual(self.post(body).status_code, 422)
        self.provider_routes.assert_not_called()

    def test_success_independent_quota_and_release(self):
        result = self.post()
        self.assertEqual(result.status_code, 200)
        self.assertEqual(result.json(), RESULT)
        self.assertEqual(result.headers["cache-control"], "private, no-store")
        self.FirestoreQuota.assert_called_once_with(self.client.return_value, document="routing")
        quota = self.FirestoreQuota.return_value
        quota.reserve.assert_called_once_with("uid")
        self.provider_routes.assert_called_once_with(A, B, "fake")
        quota.release.assert_called_once_with(quota.reserve.return_value)

    def test_quota_failure_never_calls_provider(self):
        self.FirestoreQuota.return_value.reserve.side_effect = QuotaDenied(30)
        response = self.post()
        self.assertEqual(response.status_code, 429)
        self.assertEqual(response.headers["retry-after"], "30")
        self.provider_routes.assert_not_called()

    def test_provider_failure_releases(self):
        self.provider_routes.side_effect = HTTPException(502)
        self.assertEqual(self.post().status_code, 502)
        self.FirestoreQuota.return_value.release.assert_called_once()


class ProviderTests(unittest.TestCase):
    def test_public_geometry_and_dedup(self):
        self.assertEqual(m.validated_routes(PAYLOAD, A, B), RESULT)
        self.assertEqual(m.validated_routes(dict(PAYLOAD, routes=PAYLOAD["routes"] * 2), A, B), RESULT)

    def test_invalid_geometry(self):
        for geometry in (
            {"type": "Point", "coordinates": GEOMETRY["coordinates"]},
            {"type": "LineString", "coordinates": [[0, 0], [1, 1]]},
            {"type": "LineString", "coordinates": [[True, 32.55], [35.86, 32.56]]},
        ):
            with self.assertRaises(ValueError):
                m.validated_routes({"code": "Ok", "routes": [{"geometry": geometry}]}, A, B)

    def test_fixed_endpoint_and_no_account_data(self):
        import json
        with patch.object(m, "build_opener") as opener:
            reply = opener.return_value.open.return_value.__enter__.return_value
            reply.read.return_value = json.dumps(PAYLOAD).encode()
            result = m.provider_routes(A, B, "fake-key")
        url = opener.return_value.open.call_args.args[0]
        parsed = urlsplit(url)
        self.assertEqual(parsed.hostname, "us1.locationiq.com")
        self.assertEqual(parsed.path, "/v1/directions/driving/35.850000,32.550000;35.860000,32.560000")
        params = parse_qs(parsed.query)
        self.assertEqual(params["alternatives"], ["1"])
        self.assertEqual(params["key"], ["fake-key"])
        self.assertNotIn("uid", params)
        self.assertEqual(result, RESULT)

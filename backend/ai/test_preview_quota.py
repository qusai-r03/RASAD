import unittest
from unittest.mock import patch

from fastapi import HTTPException

from backend.ai.routes import PreviewQuota


class QuotaTests(unittest.TestCase):
    def setUp(self):
        self.quota = PreviewQuota()

    def reserve_at(self, uid, now, release=True):
        with patch("backend.ai.routes.time.monotonic", return_value=now):
            self.quota.reserve(uid)
        if release:
            self.quota.release()

    def test_account_cooldown(self):
        self.reserve_at("a", 100)
        with self.assertRaises(HTTPException) as caught:
            self.reserve_at("a", 110)
        self.assertEqual(caught.exception.status_code, 429)
        self.assertEqual(caught.exception.headers["Retry-After"], "20")
        self.reserve_at("a", 130)

    def test_global_minute(self):
        for i in range(3):
            self.reserve_at(str(i), 100 + i)
        with self.assertRaises(HTTPException):
            self.reserve_at("other", 103)
        self.reserve_at("other", 160)

    def test_global_day(self):
        for i in range(20):
            self.reserve_at(str(i), 100 + 61 * i)
        with self.assertRaises(HTTPException) as caught:
            self.reserve_at("other", 2000)
        self.assertEqual(caught.exception.status_code, 429)
        self.reserve_at("other", 86500)

    def test_concurrent_call(self):
        self.reserve_at("a", 100, release=False)
        with self.assertRaises(HTTPException):
            self.reserve_at("b", 101)
        self.quota.release()
        self.reserve_at("b", 101)

    def test_rejected_attempt_does_not_spend_quota(self):
        self.reserve_at("a", 100)
        for _ in range(5):
            with self.assertRaises(HTTPException):
                self.reserve_at("a", 101)
        self.assertEqual(len(self.quota.calls), 1)

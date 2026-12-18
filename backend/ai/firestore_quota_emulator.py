"""Durable quota tests using only the local demo emulator."""

import unittest

from concurrent.futures import ThreadPoolExecutor
from threading import Barrier

from backend.ai.firestore_receipts_emulator import (
    create_client,
)

from backend.ai.firestore_quota import (
    COLLECTION,
    DOCUMENT,
    FirestoreQuota,
    InvalidQuotaState,
    QuotaDenied,
)


class FirestoreQuotaIntegrationTests(
    unittest.TestCase
):

    @classmethod
    def setUpClass(cls):
        cls.db = create_client()
        cls.second_db = create_client()

    @classmethod
    def tearDownClass(cls):
        cls.db.close()
        cls.second_db.close()

    def setUp(self):
        self.now = 100.0

        self.ref = self.db.collection(
            COLLECTION
        ).document(DOCUMENT)

        # Only the isolated demo emulator is used.
        self.ref.delete()

        self.first = FirestoreQuota(
            self.db,
            clock=lambda: self.now
        )

        self.second = FirestoreQuota(
            self.second_db,
            clock=lambda: self.now
        )

    def test_shared_account_cooldown(self):
        token = self.first.reserve("citizen-a")

        self.first.release(token)

        self.now = 110

        with self.assertRaises(QuotaDenied):
            self.second.reserve("citizen-a")

        self.now = 130

        token = self.second.reserve("citizen-a")

        self.assertTrue(
            self.second.release(token)
        )

    def test_shared_global_minute_limit(self):
        for i in range(3):
            self.now = 100 + i

            store = (
                self.first
                if i % 2 == 0
                else self.second
            )

            token = store.reserve(str(i))

            store.release(token)

        self.now = 103

        with self.assertRaises(QuotaDenied):
            self.second.reserve("other")

        self.assertEqual(
            len(self.ref.get().to_dict()["calls"]),
            3
        )

        self.now = 160

        self.second.reserve("other")

    def test_shared_rolling_day_limit(self):
        for i in range(20):
            self.now = 100 + i * 61

            store = (
                self.first
                if i % 2 == 0
                else self.second
            )

            token = store.reserve(str(i))

            store.release(token)

        self.now = 2000

        with self.assertRaises(QuotaDenied):
            self.second.reserve("other")

        self.assertEqual(
            len(self.ref.get().to_dict()["calls"]),
            20
        )

        self.now = 86500

        self.second.reserve("other")

    def test_concurrent_reservations(self):
        barrier = Barrier(3)

        def attempt(i):
            store = FirestoreQuota(
                self.db if i % 2 == 0
                else self.second_db,
                clock=lambda: self.now
            )

            barrier.wait(timeout=10)

            try:
                store.reserve(f"citizen-{i}")

                return True

            except QuotaDenied:
                return False

        with ThreadPoolExecutor(
            max_workers=3
        ) as executor:

            results = list(
                executor.map(
                    attempt,
                    range(3)
                )
            )

        self.assertEqual(
            results.count(True), 1
        )

        self.assertEqual(
            len(self.ref.get().to_dict()["calls"]),
            1
        )

    def test_expired_lease_and_stale_release(self):
        first_token = self.first.reserve(
            "citizen-a"
        )

        self.now = 220

        second_token = self.second.reserve(
            "citizen-b"
        )

        self.now = 221

        self.assertFalse(
            self.first.release(first_token)
        )

        with self.assertRaises(QuotaDenied):
            self.first.reserve("citizen-c")

        self.assertTrue(
            self.second.release(second_token)
        )

    def test_corrupted_state_fails_closed(self):
        self.ref.set({
            "version": 1,
            "calls": "corrupted",
            "lease": None,
            "lastObservedAt": 100,
        })

        with self.assertRaises(
            InvalidQuotaState
        ):
            self.first.reserve("citizen-a")

        self.assertEqual(
            self.ref.get().to_dict()["calls"],
            "corrupted"
        )


if __name__ == "__main__":
    unittest.main(verbosity=2)

import unittest

from backend.ai.firestore_quota import (
    FirestoreQuota,
    InvalidQuotaState,
    QuotaDenied,
    initial_state,
    reservation_state,
    release_state,
)


class DurableQuotaTests(unittest.TestCase):

    def setUp(self):
        self.state = initial_state()

    def reserve(self, uid, token, now):
        self.state = reservation_state(
            self.state,
            uid,
            token,
            now,
        )

    def release(self, token, now):
        self.state, released = release_state(
            self.state,
            token,
            now,
        )

        return released

    def test_request_is_recorded(self):
        self.reserve("a", "token-a", 100)

        self.assertEqual(
            len(self.state["calls"]), 1
        )

    def test_account_cooldown(self):
        self.reserve("a", "first", 100)
        self.release("first", 101)

        with self.assertRaises(QuotaDenied):
            self.reserve("a", "second", 120)

        self.reserve("a", "second", 130)

    def test_global_minute_limit(self):
        for i in range(3):
            self.reserve(
                str(i), str(i), 100 + i
            )

            self.release(str(i), 100 + i)

        with self.assertRaises(QuotaDenied):
            self.reserve("other", "new", 103)

        self.reserve("other", "new", 160)

    def test_rolling_day_limit(self):
        for i in range(20):
            now = 100 + i * 61

            self.reserve(
                str(i), str(i), now
            )

            self.release(str(i), now)

        with self.assertRaises(QuotaDenied):
            self.reserve("other", "new", 2000)

        self.reserve(
            "other", "new", 86500
        )

    def test_active_lease_blocks_another_worker(self):
        self.reserve("a", "first", 100)

        with self.assertRaises(QuotaDenied):
            self.reserve("b", "second", 101)

    def test_stale_release_cannot_clear_new_lease(self):
        self.reserve("a", "first", 100)

        self.reserve("b", "second", 220)

        self.assertFalse(
            self.release("first", 221)
        )

        with self.assertRaises(QuotaDenied):
            self.reserve("c", "third", 222)

        self.assertTrue(
            self.release("second", 223)
        )

    def test_release_does_not_refund_request(self):
        self.reserve("a", "first", 100)
        self.release("first", 101)

        self.assertEqual(
            len(self.state["calls"]), 1
        )

    def test_rejected_request_is_not_recorded(self):
        self.reserve("a", "first", 100)

        with self.assertRaises(QuotaDenied):
            self.reserve("b", "second", 101)

        self.assertEqual(
            len(self.state["calls"]), 1
        )

    def test_corrupt_state_fails_closed(self):
        self.state["calls"] = "invalid"

        with self.assertRaises(
            InvalidQuotaState
        ):
            self.reserve("a", "first", 100)

    def test_clock_rollback_fails_closed(self):
        self.reserve("a", "first", 100)

        with self.assertRaises(
            InvalidQuotaState
        ):
            self.reserve("b", "second", 99)


if __name__ == "__main__":
    unittest.main()

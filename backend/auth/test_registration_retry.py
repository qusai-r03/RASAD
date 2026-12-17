import unittest
from unittest.mock import MagicMock, patch

from google.api_core.exceptions import (
    Aborted,
    PermissionDenied,
    DeadlineExceeded,
)

from backend.auth import registration_store as store


class RegistrationRetryTests(unittest.TestCase):

    def setUp(self):
        self.db = MagicMock()
        self.data = MagicMock()
        self.uid = "test-user"

        self.db.transaction.side_effect = (
            lambda **kwargs: MagicMock()
        )

        def apply_patch(target, name, **kwargs):
            item = patch.object(target, name, **kwargs)
            result = item.start()
            self.addCleanup(item.stop)
            return result

        self.sleep = apply_patch(store.time, "sleep")

        self.uniform = apply_patch(
            store.random,
            "uniform",
            return_value=0.1,
        )

        self.write = apply_patch(store, "_write_citizen")

        self.decorator = apply_patch(
            store.firestore,
            "transactional",
            side_effect=lambda function: function,
        )

    def register(self):
        return store.register_citizen(
            self.db,
            self.uid,
            self.data,
        )

    def test_immediate_success(self):
        self.register()
        self.write.assert_called_once()
        self.sleep.assert_not_called()

    def test_aborted_then_success(self):
        self.write.side_effect = [
            Aborted("Transaction lock timeout"),
            None,
        ]

        self.register()

        self.assertEqual(self.write.call_count, 2)
        self.sleep.assert_called_once()

    def test_wrapped_aborted_then_success(self):
        error = ValueError("Failed to commit transaction")
        error.__cause__ = Aborted("Transaction lock timeout")

        self.write.side_effect = [error, None]

        self.register()

        self.assertEqual(self.write.call_count, 2)
        self.sleep.assert_called_once()

    def test_multiple_aborts_then_success(self):
        self.write.side_effect = [
            Aborted("contention"),
            Aborted("contention"),
            Aborted("contention"),
            None,
        ]

        self.register()

        self.assertEqual(self.write.call_count, 4)
        self.assertEqual(self.sleep.call_count, 3)

    def test_retry_limit(self):
        self.write.side_effect = Aborted("contention")

        with self.assertRaises(Aborted):
            self.register()

        self.assertEqual(
            self.write.call_count,
            store.MAX_REGISTRATION_ATTEMPTS,
        )

        self.assertEqual(
            self.sleep.call_count,
            store.MAX_REGISTRATION_ATTEMPTS - 1,
        )

    def test_duplicate_never_retried(self):
        self.write.side_effect = store.RegistrationConflict()

        with self.assertRaises(store.RegistrationConflict):
            self.register()

        self.write.assert_called_once()
        self.sleep.assert_not_called()

    def test_duplicate_after_contention(self):
        self.write.side_effect = [
            Aborted("contention"),
            store.RegistrationConflict(),
        ]

        with self.assertRaises(store.RegistrationConflict):
            self.register()

        self.assertEqual(self.write.call_count, 2)
        self.sleep.assert_called_once()

    def test_unrelated_value_error_not_retried(self):
        self.write.side_effect = ValueError("bad data")

        with self.assertRaises(ValueError):
            self.register()

        self.write.assert_called_once()
        self.sleep.assert_not_called()

    def test_permission_denied_not_retried(self):
        self.write.side_effect = PermissionDenied("denied")

        with self.assertRaises(PermissionDenied):
            self.register()

        self.write.assert_called_once()
        self.sleep.assert_not_called()

    def test_unknown_commit_outcome_not_retried(self):
        self.write.side_effect = DeadlineExceeded("timeout")

        with self.assertRaises(DeadlineExceeded):
            self.register()

        self.write.assert_called_once()
        self.sleep.assert_not_called()

    def test_new_transaction_every_attempt(self):
        self.write.side_effect = [
            Aborted("contention"),
            None,
        ]

        self.register()

        self.assertEqual(self.db.transaction.call_count, 2)

        first = self.write.call_args_list[0].args[0]
        second = self.write.call_args_list[1].args[0]

        self.assertIsNot(first, second)

    def test_backoff_increases(self):
        self.write.side_effect = [
            Aborted("contention"),
            Aborted("contention"),
            Aborted("contention"),
            None,
        ]

        self.register()

        limits = [
            call.args[1]
            for call in self.uniform.call_args_list
        ]

        self.assertEqual(limits, [0.25, 0.5, 1.0])

    def test_invalid_uid_never_retried(self):
        with self.assertRaises(ValueError):
            store.register_citizen(
                self.db,
                "",
                self.data,
            )

        self.db.transaction.assert_not_called()
        self.sleep.assert_not_called()


if __name__ == "__main__":
    unittest.main()

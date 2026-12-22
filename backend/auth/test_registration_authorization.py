import unittest
from datetime import datetime, timedelta, timezone
from unittest.mock import MagicMock, patch

from backend.auth import registration_authorization as service
from backend.auth.schemas import CompleteCitizenRegistrationRequest


class AuthorizationTests(unittest.TestCase):
    def setUp(self):
        self.uid = "test-citizen-uid"

        self.now = datetime(
            2026, 1, 1, 12, 0, 0,
            tzinfo=timezone.utc,
        )

        self.data = CompleteCitizenRegistrationRequest(
            firstName="Test",
            lastName="Citizen",
            nationalId="0123456789",
            dateOfBirth="2000-05-15",
            phoneNumber="+962790000000",
        )

        self.token, self.record = service.create_authorization(
            self.uid,
            self.data,
            now=self.now,
        )

    def validate(self, **changes):
        return service.validate_authorization(
            changes.get("record", self.record),
            changes.get("token", self.token),
            changes.get("uid", self.uid),
            changes.get("data", self.data),
            now=changes.get("now", self.now),
        )

    def reject(self, **changes):
        with self.assertRaises(
            service.InvalidRegistrationAuthorization
        ):
            self.validate(**changes)

    def changed_data(self, **changes):
        return CompleteCitizenRegistrationRequest(
            **{**self.data.model_dump(), **changes}
        )

    def test_valid_authorization(self):
        self.assertTrue(self.validate())

    def test_generated_token_length(self):
        self.assertEqual(len(self.token), 43)

    def test_random_tokens_are_distinct(self):
        second, _ = service.create_authorization(
            self.uid,
            self.data,
            now=self.now,
        )
        self.assertNotEqual(self.token, second)

    def test_five_minute_lifetime(self):
        self.assertEqual(
            self.record["expiresAt"] - self.record["issuedAt"],
            timedelta(minutes=5),
        )

    def test_valid_before_expiry(self):
        self.assertTrue(
            self.validate(
                now=self.now + timedelta(seconds=299)
            )
        )

    def test_exact_expiry_rejected(self):
        self.reject(
            now=self.now + timedelta(seconds=300)
        )

    def test_expired_authorization_rejected(self):
        self.reject(
            now=self.now + timedelta(minutes=6)
        )

    def test_future_authorization_rejected(self):
        self.reject(
            now=self.now - timedelta(seconds=1)
        )

    def test_extended_expiration_rejected(self):
        record = dict(self.record)
        record["expiresAt"] = self.now + timedelta(hours=1)
        self.reject(record=record)

    def test_consumed_authorization_rejected(self):
        record = dict(self.record, consumed=True)
        self.reject(record=record)

    def test_missing_consumption_state_rejected(self):
        record = dict(self.record)
        del record["consumed"]
        self.reject(record=record)

    def test_numeric_consumption_state_rejected(self):
        self.reject(record=dict(self.record, consumed=0))

    def test_different_uid_rejected(self):
        self.reject(uid="other-user")

    def test_empty_uid_rejected(self):
        self.reject(uid="")

    def test_invalid_uid_path_rejected(self):
        self.reject(uid="bad/uid")

    def test_wrong_national_id_rejected(self):
        self.reject(
            data=self.changed_data(nationalId="9999999999")
        )

    def test_wrong_phone_rejected(self):
        self.reject(
            data=self.changed_data(phoneNumber="+962780000000")
        )

    def test_wrong_first_name_rejected(self):
        self.reject(
            data=self.changed_data(firstName="Another")
        )

    def test_wrong_last_name_rejected(self):
        self.reject(
            data=self.changed_data(lastName="Another")
        )

    def test_wrong_birth_date_rejected(self):
        self.reject(
            data=self.changed_data(dateOfBirth="1999-01-01")
        )

    def test_arabic_names_supported(self):
        data = self.changed_data(
            firstName="\u0623\u062d\u0645\u062f",
            lastName="\u0639\u0644\u064a",
        )

        token, record = service.create_authorization(
            self.uid,
            data,
            now=self.now,
        )

        self.assertTrue(
            self.validate(
                record=record,
                token=token,
                data=data,
            )
        )

    def test_wrong_token_rejected(self):
        replacement = "A" if self.token[0] != "A" else "B"

        self.reject(
            token=replacement + self.token[1:]
        )

    def test_missing_token_rejected(self):
        self.reject(token=None)

    def test_empty_token_rejected(self):
        self.reject(token="")

    def test_short_token_rejected(self):
        self.reject(token="123456")

    def test_oversized_token_rejected(self):
        self.reject(token="A" * 500)

    def test_invalid_characters_rejected(self):
        self.reject(token="!" * 43)

    def test_wrong_purpose_rejected(self):
        self.reject(
            record=dict(self.record, purpose="password-reset")
        )

    def test_wrong_version_rejected(self):
        self.reject(record=dict(self.record, version=2))

    def test_invalid_digest_rejected(self):
        self.reject(
            record=dict(self.record, digest="invalid")
        )

    def test_missing_record_rejected(self):
        self.reject(record=None)

    def test_missing_expiration_rejected(self):
        record = dict(self.record)
        del record["expiresAt"]
        self.reject(record=record)

    def test_no_plaintext_token_in_record(self):
        self.assertNotIn(self.token, str(self.record))

    def test_no_plaintext_personal_information(self):
        stored = str(self.record)

        for value in [
            self.uid,
            self.data.nationalId,
            self.data.phoneNumber,
            self.data.firstName,
            self.data.lastName,
            self.data.dateOfBirth,
        ]:
            self.assertNotIn(value, stored)

    def test_no_password_fields(self):
        self.assertNotIn("password", self.record)
        self.assertNotIn("confirmPassword", self.record)

    def test_document_id_stable(self):
        first = service.authorization_document_id(self.uid)
        second = service.authorization_document_id(self.uid)
        self.assertEqual(first, second)

    def test_document_id_differs_between_users(self):
        first = service.authorization_document_id(self.uid)
        second = service.authorization_document_id("other-user")
        self.assertNotEqual(first, second)

    def test_document_id_does_not_expose_uid(self):
        document = service.authorization_document_id(self.uid)
        self.assertNotIn(self.uid, document)

    def test_transactional_read(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = db.collection.return_value.document.return_value

        reference.get.return_value.exists = True
        reference.get.return_value.to_dict.return_value = self.record

        with patch.object(
            service,
            "utc_now",
            return_value=self.now,
        ):
            result = service.read_authorization(
                transaction,
                db,
                self.token,
                self.uid,
                self.data,
            )

        self.assertIs(result, reference)

        reference.get.assert_called_once_with(
            transaction=transaction
        )

        transaction.delete.assert_not_called()

    def test_missing_transaction_record_rejected(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = db.collection.return_value.document.return_value
        reference.get.return_value.exists = False

        with self.assertRaises(
            service.InvalidRegistrationAuthorization
        ):
            service.read_authorization(
                transaction,
                db,
                self.token,
                self.uid,
                self.data,
            )

        transaction.delete.assert_not_called()

    def test_consumption_uses_transaction(self):
        transaction = MagicMock()
        reference = MagicMock()

        service.consume_authorization(
            transaction,
            reference,
        )

        transaction.update.assert_called_once_with(
            reference,
            {"consumed": True},
        )
        transaction.delete.assert_not_called()
        reference.delete.assert_not_called()

    def test_reissued_token_invalidates_old_token(self):
        new_token, new_record = service.create_authorization(
            self.uid,
            self.data,
            now=self.now,
        )

        self.reject(record=new_record, token=self.token)

        self.assertTrue(
            self.validate(
                record=new_record,
                token=new_token,
            )
        )



    def test_consumed_record_requires_matching_token(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = db.collection.return_value.document.return_value

        reference.get.return_value.exists = True
        reference.get.return_value.to_dict.return_value = dict(
            self.record,
            consumed=True,
        )

        with patch.object(service, "utc_now", return_value=self.now):
            with self.assertRaises(service.CompletedAuthorization):
                service.read_authorization(
                    transaction,
                    db,
                    self.token,
                    self.uid,
                    self.data,
                )

        transaction.update.assert_not_called()

    def test_consumed_record_rejects_forged_token(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = db.collection.return_value.document.return_value

        reference.get.return_value.exists = True
        reference.get.return_value.to_dict.return_value = dict(
            self.record,
            consumed=True,
        )

        forged = (
            ("B" if self.token[0] == "A" else "A")
            + self.token[1:]
        )

        with patch.object(service, "utc_now", return_value=self.now):
            with self.assertRaises(
                service.InvalidRegistrationAuthorization
            ):
                service.read_authorization(
                    transaction,
                    db,
                    forged,
                    self.uid,
                    self.data,
                )

    def test_consumed_record_still_expires(self):
        db = MagicMock()
        transaction = MagicMock()

        reference = db.collection.return_value.document.return_value

        reference.get.return_value.exists = True
        reference.get.return_value.to_dict.return_value = dict(
            self.record,
            consumed=True,
        )

        with patch.object(
            service,
            "utc_now",
            return_value=self.now + timedelta(minutes=6),
        ):
            with self.assertRaises(
                service.InvalidRegistrationAuthorization
            ):
                service.read_authorization(
                    transaction,
                    db,
                    self.token,
                    self.uid,
                    self.data,
                )

if __name__ == "__main__":
    unittest.main()

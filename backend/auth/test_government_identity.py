import unittest
from unittest.mock import Mock, patch

from backend.auth import government_service as gov


class IdentityTests(unittest.TestCase):
    def setUp(self):
        self.args = ["9000000001", "Test", "Citizen", "2000-02-29"]

        self.row = dict(zip(
            ["nationalId", "firstName", "lastName", "dateOfBirth"],
            self.args
        ))

        self.app = self.enterContext(
            patch.object(gov.firebase_admin, "get_app")
        )

        self.client = self.enterContext(
            patch.object(gov.firestore, "client")
        )

        self.collection = self.client.return_value.collection
        self.query = self.collection.return_value.where.return_value
        self.get = self.query.limit.return_value.get

        self.doc = Mock()
        self.doc.to_dict.return_value = self.row
        self.get.return_value = [self.doc]

    def verify(self):
        return gov.verify_government_citizen(*self.args)

    def test_match_and_database(self):
        self.assertTrue(self.verify())

        self.app.assert_called_once_with("government")
        self.client.assert_called_once_with(app=self.app.return_value)
        self.collection.assert_called_once_with("gov_citizens")
        self.query.limit.assert_called_once_with(2)

    def test_arabic_and_middle_names(self):
        self.args[1:3] = [
            " \u0632\u0627\u0647\u064a ",
            "\u062e\u0627\u0644\u062f"
        ]

        self.row.update(
            firstName=self.args[1].strip(),
            lastName=self.args[2],
            middleName="ignored"
        )

        self.assertTrue(self.verify())

    def test_whitespace_and_case(self):
        self.args[1] = "  TEST  "
        self.assertTrue(self.verify())

    def test_missing_record(self):
        self.get.return_value = []
        self.assertFalse(self.verify())

    def test_duplicates(self):
        self.get.return_value = [self.doc, self.doc]
        self.assertFalse(self.verify())

    def test_mismatch_each_field(self):
        for key in self.row:
            with self.subTest(field=key), patch.dict(
                self.row, {key: "different"}
            ):
                self.assertFalse(self.verify())

    def test_missing_fields(self):
        for key in list(self.row):
            with self.subTest(field=key), patch.dict(self.row):
                del self.row[key]
                self.assertFalse(self.verify())

    def test_invalid_input_avoids_database(self):
        for i, bad in [
            (0, "123"),
            (0, "123456789a"),
            (0, None),
            (1, "  "),
            (2, ""),
            (1, "x" * 101),
            (3, "2023-02-29"),
            (3, "2999-01-01"),
            (3, "20000229"),
        ]:
            with self.subTest(index=i, value=bad):
                old = self.args[i]
                self.args[i] = bad
                self.assertFalse(self.verify())
                self.args[i] = old

        self.client.assert_not_called()

    def test_blank_names_never_match(self):
        self.args[1] = " "
        del self.row["firstName"]
        self.assertFalse(self.verify())

    def test_database_failure_cannot_verify(self):
        self.get.side_effect = RuntimeError("offline")

        with self.assertRaises(RuntimeError):
            self.verify()


if __name__ == "__main__":
    unittest.main()

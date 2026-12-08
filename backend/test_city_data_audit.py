import unittest
from backend.city_data_audit import audit


class CityDataAuditTests(unittest.TestCase):
    def test_aggregate_and_legacy(self):
        result = audit(
            [{"role": "employee", "accountStatus": "active", "cityId": "amman", "cityName": "Amman"},
             {"role": "employee", "accountStatus": "active", "cityId": " Amman "}],
            [{"cityId": "amman", "cityName": "Amman", "status": "pending", "citizenId": "private"},
             {"cityId": "irbid", "status": "resolved", "citizenId": "private"},
             {"municipalityId": "amman", "status": "pending"}],
        )
        self.assertEqual(result["employees"]["active_city_not_in_backend_registry"], 1)
        self.assertEqual(result["reports"]["legacy_municipality_without_valid_city"], 1)
        self.assertEqual(result["reports"]["legacy_operational_status_needs_review"], 1)
        self.assertEqual(result["cities_with_reports_but_no_active_employee"], ["irbid"])
        self.assertNotIn("private", str(result))


if __name__ == "__main__":
    unittest.main()

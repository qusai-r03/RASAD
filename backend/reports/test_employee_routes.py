import unittest
from unittest.mock import patch

from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from backend.reports.employee_routes import router


class EmployeeRouteTests(unittest.TestCase):

    def setUp(self):
        app = FastAPI()
        app.include_router(router)

        self.client = TestClient(app)
        self.url = "/reports/report-001/review"

        self.headers = {
            "Authorization": "Bearer test-token"
        }

        self.payload = {
            "decision": "approved",
            "officialCategory": "pothole",
            "priority": "high",
        }

    @patch("backend.reports.employee_routes.review_complaint")
    def test_missing_token(self, review):
        response = self.client.post(
            self.url,
            json=self.payload,
        )

        self.assertIn(response.status_code, (401, 403))
        review.assert_not_called()

    @patch("backend.reports.employee_routes.verify_employee_token")
    @patch("backend.reports.employee_routes.review_complaint")
    def test_invalid_token(self, review, verify):
        verify.side_effect = HTTPException(
            status_code=401,
            detail="Invalid token",
        )

        response = self.client.post(
            self.url,
            json=self.payload,
            headers=self.headers,
        )

        self.assertEqual(response.status_code, 401)
        review.assert_not_called()

    @patch("backend.reports.employee_routes.review_complaint")
    def test_spoofed_employee_identity(self, review):
        response = self.client.post(
            self.url,
            headers=self.headers,
            json={
                **self.payload,
                "employeeId": "another-employee",
            },
        )

        self.assertEqual(response.status_code, 422)
        review.assert_not_called()

    @patch("backend.reports.employee_routes.review_complaint")
    def test_spoofed_city_assignment(self, review):
        response = self.client.post(
            self.url,
            headers=self.headers,
            json={
                **self.payload,
                "cityId": "irbid",
            },
        )

        self.assertEqual(response.status_code, 422)
        review.assert_not_called()

    @patch("backend.reports.employee_routes.review_complaint")
    def test_invalid_review_decision(self, review):
        response = self.client.post(
            self.url,
            headers=self.headers,
            json={"decision": "unknown"},
        )

        self.assertEqual(response.status_code, 422)
        review.assert_not_called()

    @patch("backend.reports.employee_routes.firestore.client")
    @patch("backend.reports.employee_routes.review_complaint")
    @patch("backend.reports.employee_routes.verify_employee_token")
    def test_approved_review(self, verify, review, database):
        verify.return_value = "employee-001"

        review.return_value = {
            "success": True,
            "reportId": "report-001",
            "reviewStatus": "approved",
        }

        response = self.client.post(
            self.url,
            headers=self.headers,
            json=self.payload,
        )

        self.assertEqual(response.status_code, 200)

        verify.assert_called_once_with("test-token")

        review.assert_called_once_with(
            db=database.return_value,
            uid="employee-001",
            report_id="report-001",
            decision="approved",
            official_category="pothole",
            priority="high",
            rejection_reason=None,
        )

    @patch("backend.reports.employee_routes.firestore.client")
    @patch("backend.reports.employee_routes.review_complaint")
    @patch("backend.reports.employee_routes.verify_employee_token")
    def test_cross_city_denied(self, verify, review, database):
        verify.return_value = "employee-001"

        review.side_effect = HTTPException(
            status_code=403,
            detail="Report is outside the assigned city",
        )

        response = self.client.post(
            self.url,
            headers=self.headers,
            json=self.payload,
        )

        self.assertEqual(response.status_code, 403)

    @patch("backend.reports.employee_routes.firestore.client")
    @patch("backend.reports.employee_routes.review_complaint")
    @patch("backend.reports.employee_routes.verify_employee_token")
    def test_duplicate_review_denied(self, verify, review, database):
        verify.return_value = "employee-001"

        review.side_effect = HTTPException(
            status_code=409,
            detail="Complaint has already been reviewed",
        )

        response = self.client.post(
            self.url,
            headers=self.headers,
            json=self.payload,
        )

        self.assertEqual(response.status_code, 409)


if __name__ == "__main__":
    unittest.main()

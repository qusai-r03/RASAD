import io
import unittest
from unittest.mock import patch, MagicMock
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from PIL import Image
from backend.reports import correction_service as s
from backend.reports.correction_images import validate_image, MAX_BYTES
from backend.reports.correction_routes import router

class CorrectionTests(unittest.TestCase):
    def setUp(self):
        self.db = MagicMock()
        self.parent = self.db.collection.return_value.document.return_value
        self.ref = self.parent.collection.return_value.document.return_value
        self.ref.id = "AbCdEfGhIjKlMnOpQrSt"
        self.report = {"citizenId": "u", "cityId": "amman"}
        self.citizen = {"role": "citizen", "accountStatus": "active"}
        self.employee = {"role": "employee", "accountStatus": "active", "cityId": "amman"}
        self.transaction = self.db.transaction.return_value

    def test_image_formats(self):
        for fmt, expected in [("JPEG", "jpg"), ("PNG", "png"), ("WEBP", "webp")]:
            b = io.BytesIO(); Image.new("RGB", (8, 8)).save(b, fmt)
            self.assertEqual(validate_image(b.getvalue()), expected)

    def test_bad_images(self):
        for data in (b"", b"fake jpg", b"x" * (MAX_BYTES+1)):
            with self.assertRaises(HTTPException): validate_image(data)

    def test_reason(self):
        self.assertEqual(s.validate_reason("other", " a "), "a")
        for kind, reason in [("bad", "x"), ("other", " "), ("other", "x"*501)]:
            with self.assertRaises(HTTPException): s.validate_reason(kind, reason)

    def test_owner_denied(self):
        with patch.object(s, "read", return_value=self.citizen), patch.object(s, "upload_image") as upload:
            with self.assertRaises(HTTPException): s.create_correction(self.db, "other", "r", "other", "why", b"fake")
            upload.assert_not_called()

    def test_inactive_denied(self):
        with patch.object(s, "read", side_effect=[self.report, {**self.citizen, "accountStatus":"inactive"}]):
            with self.assertRaises(HTTPException): s.create_correction(self.db,"u","r","other","why")
        self.transaction.create.assert_not_called()

    def test_no_image(self):
        with patch.object(s, "read", side_effect=[self.report,self.citizen,self.report,self.citizen]), patch.object(s.firestore,"transactional",side_effect=lambda f:f), patch.object(s,"upload_image") as upload:
            result=s.create_correction(self.db,"u","r","other","why")
        self.assertFalse(result["hasImage"]); upload.assert_not_called()
        self.assertIsNone(self.transaction.create.call_args.args[1]["imagePublicId"])

    def test_image_metadata(self):
        with patch.object(s,"read",side_effect=[self.report,self.citizen,self.report,self.citizen]), patch.object(s.firestore,"transactional",side_effect=lambda f:f), patch.object(s,"validate_image",return_value="jpg"), patch.object(s,"upload_image") as upload:
            result=s.create_correction(self.db,"u","r","other","why",b"image")
        self.assertTrue(result["hasImage"]); upload.assert_called_once()
        self.assertEqual(self.transaction.create.call_args.args[1]["status"],"pending")

    def test_ownership_rechecked_and_cleanup(self):
        with patch.object(s,"read",side_effect=[self.report,self.citizen,self.report,None,None]), patch.object(s.firestore,"transactional",side_effect=lambda f:f), patch.object(s,"validate_image",return_value="jpg"), patch.object(s,"upload_image"), patch.object(s,"delete_image") as delete:
            with self.assertRaises(HTTPException): s.create_correction(self.db,"u","r","other","why",b"image")
        delete.assert_called_once(); self.transaction.create.assert_not_called()

    def test_image_access(self):
        req={"reportId":"r","citizenId":"u","hasImage":True,"imagePublicId":"rasd/corrections/r/q","imageFormat":"jpg"}
        for citizen, employee in [(self.citizen,None),(None,self.employee)]:
            with patch.object(s,"read",side_effect=[self.report,citizen,employee,req]), patch.object(s.firestore,"transactional",side_effect=lambda f:f), patch.object(s,"signed_image_url",return_value="https://example.invalid/signed") as sign:
                self.assertEqual(s.get_correction_image(self.db,"u","r","q")["expiresIn"],300); sign.assert_called_once()

    def test_cross_city_denied(self):
        with patch.object(s,"read",side_effect=[self.report,None,{**self.employee,"cityId":"irbid"}]), patch.object(s.firestore,"transactional",side_effect=lambda f:f), patch.object(s,"signed_image_url") as sign:
            with self.assertRaises(HTTPException): s.get_correction_image(self.db,"other","r","q")
            sign.assert_not_called()

    def test_legacy_no_image(self):
        with patch.object(s,"read",side_effect=[self.report,self.citizen,None,{"reportId":"r","citizenId":"u"}]), patch.object(s.firestore,"transactional",side_effect=lambda f:f):
            with self.assertRaises(HTTPException) as e: s.get_correction_image(self.db,"u","r","q")
            self.assertEqual(e.exception.status_code,404)

class RouteTests(unittest.TestCase):
    def setUp(self):
        app=FastAPI(); app.include_router(router); self.client=TestClient(app)
    def test_missing_token(self):
        self.assertIn(self.client.post("/reports/r/correction-requests",data={"reasonType":"other","reason":"why"}).status_code,(401,403))
    @patch("backend.reports.correction_routes.firestore.client")
    @patch("backend.reports.correction_routes.create_correction")
    @patch("backend.reports.correction_routes.verify_employee_token",return_value="u")
    def test_submit(self,verify,create,db):
        create.return_value={"success":True,"hasImage":False}
        response=self.client.post("/reports/r/correction-requests",headers={"Authorization":"Bearer token"},data={"reasonType":"other","reason":"why"})
        self.assertEqual(response.status_code,201); create.assert_called_once_with(db.return_value,"u","r","other","why",None)
    @patch("backend.reports.correction_routes.firestore.client")
    @patch("backend.reports.correction_routes.get_correction_image",return_value={"success":True})
    @patch("backend.reports.correction_routes.verify_employee_token",return_value="u")
    def test_retrieve(self,verify,get,db):
        response=self.client.get("/reports/r/correction-requests/q/image",headers={"Authorization":"Bearer token"})
        self.assertEqual(response.status_code,200); self.assertEqual(response.headers["cache-control"],"no-store")

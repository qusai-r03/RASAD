import io
import unittest

from PIL import Image

from backend.reports import test_routes as existing


class ReportUploadSecurityTests(unittest.TestCase):

    def setUp(self):
        self.api = existing.ReportCreationTests(
            "test_successful_report_creation"
        )

        self.api.setUp()

        self.addCleanup(self.api.doCleanups)
        self.addCleanup(self.api.client.close)

    def generate(self, fmt):
        buffer = io.BytesIO()

        Image.new(
            "RGB",
            (64, 64),
            (30, 100, 180),
        ).save(buffer, format=fmt)

        return buffer.getvalue()

    def submit(
        self,
        content,
        mime="image/jpeg",
        filename="image.jpg",
    ):
        return self.api.client.post(
            "/reports/",
            data={
                "category": "pothole",
                "description": "Temporary security test",
                "latitude": "31.9539",
                "longitude": "35.9106",
            },
            files={
                "image": (
                    filename,
                    content,
                    mime,
                )
            },
            headers={
                "Authorization": "Bearer test-token"
            },
        )

    def denied(self, content, mime="image/jpeg"):
        response = self.submit(content, mime)

        self.assertEqual(
            response.status_code,
            400,
            response.text,
        )

        self.api.upload_image.assert_not_called()
        self.api.report_document.set.assert_not_called()

        self.api.geographic_service.resolve.assert_not_called()

    def test_valid_jpeg(self):
        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 200)
        self.api.upload_image.assert_called_once()

    def test_valid_png(self):
        response = self.submit(
            self.generate("PNG"),
            "image/png",
            "image.png",
        )

        self.assertEqual(response.status_code, 200)
        self.api.upload_image.assert_called_once()

    def test_valid_webp(self):
        response = self.submit(
            self.generate("WEBP"),
            "image/webp",
            "image.webp",
        )

        self.assertEqual(response.status_code, 200)
        self.api.upload_image.assert_called_once()

    def test_empty_image_denied(self):
        self.denied(b"")

    def test_fake_jpeg_denied(self):
        self.denied(b"not-a-real-image")

    def test_corrupted_jpeg_denied(self):
        self.denied(self.generate("JPEG")[:25])

    def test_fake_png_denied(self):
        self.denied(b"invalid-png", "image/png")

    def test_png_disguised_as_jpeg_denied(self):
        self.denied(
            self.generate("PNG"),
            "image/jpeg",
        )

    def test_jpeg_disguised_as_png_denied(self):
        self.denied(
            self.generate("JPEG"),
            "image/png",
        )

    def test_webp_disguised_as_jpeg_denied(self):
        self.denied(
            self.generate("WEBP"),
            "image/jpeg",
        )

    def test_disallowed_mime_denied(self):
        self.denied(
            self.generate("JPEG"),
            "application/octet-stream",
        )

    def test_oversized_image_denied(self):
        self.denied(b"x" * (5 * 1024 * 1024 + 1))

    def test_unsupported_gif_denied(self):
        self.denied(
            self.generate("GIF"),
            "image/jpeg",
        )

    def test_animated_png_denied(self):
        buffer = io.BytesIO()

        first = Image.new("RGB", (32, 32), "red")
        second = Image.new("RGB", (32, 32), "blue")

        first.save(
            buffer,
            format="PNG",
            save_all=True,
            append_images=[second],
            duration=100,
            loop=0,
        )

        self.denied(
            buffer.getvalue(),
            "image/png",
        )

    def test_pixel_limit_enforced(self):
        buffer = io.BytesIO()

        Image.new(
            "1",
            (5000, 4001),
        ).save(buffer, format="PNG")

        self.denied(
            buffer.getvalue(),
            "image/png",
        )

    def test_revoked_token_check_enabled(self):
        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 200)

        self.api.verify_token.assert_called_once_with(
            "test-token",
            check_revoked=True,
        )

    def test_invalid_token_denied_before_upload(self):
        self.api.verify_token.side_effect = ValueError(
            "Invalid token"
        )

        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 401)

        self.api.upload_image.assert_not_called()
        self.api.report_document.set.assert_not_called()

    def test_inactive_account_denied(self):
        self.api.citizen_snapshot.to_dict.return_value = {
            "role": "citizen",
            "accountStatus": "inactive",
        }

        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 403)

        self.api.upload_image.assert_not_called()
        self.api.report_document.set.assert_not_called()

    def test_suspended_account_denied(self):
        self.api.citizen_snapshot.to_dict.return_value = {
            "role": "citizen",
            "accountStatus": "suspended",
        }

        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 403)

        self.api.upload_image.assert_not_called()
        self.api.report_document.set.assert_not_called()

    def test_employee_submission_denied(self):
        self.api.citizen_snapshot.to_dict.return_value = {
            "role": "employee",
            "accountStatus": "active",
        }

        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 403)

        self.api.upload_image.assert_not_called()
        self.api.report_document.set.assert_not_called()

    def test_existing_image_url_contract_preserved(self):
        response = self.submit(self.generate("JPEG"))

        self.assertEqual(response.status_code, 200)

        self.assertEqual(
            response.json()["imageUrl"],
            "https://example.com/test-image.jpg",
        )

        stored = self.api.saved_report()

        self.assertEqual(
            stored["imageUrl"],
            "https://example.com/test-image.jpg",
        )


if __name__ == "__main__":
    unittest.main()

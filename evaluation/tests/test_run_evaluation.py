from __future__ import annotations

import csv
import json
import tempfile
import unittest
import urllib.error
from pathlib import Path
from unittest.mock import patch

from PIL import Image

from evaluation import run_evaluation as runner


class EvaluationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary_directory = tempfile.TemporaryDirectory()
        self.root = Path(self.temporary_directory.name)
        (self.root / "images").mkdir()

    def tearDown(self) -> None:
        self.temporary_directory.cleanup()

    def make_image(self, name: str = "sample.png") -> Path:
        path = self.root / "images" / name
        value = sum(name.encode("utf-8")) % 256
        Image.new("RGB", (4, 4), color=(value, 50, 75)).save(path)
        return path

    def write_manifest(self, rows: list[dict[str, str]]) -> Path:
        path = self.root / "manifest.csv"
        with path.open("w", encoding="utf-8", newline="") as manifest_file:
            writer = csv.DictWriter(manifest_file, fieldnames=runner.MANIFEST_FIELDS)
            writer.writeheader()
            writer.writerows(rows)
        return path

    def sample_row(
        self,
        image_path: str = "images/sample.png",
        expected_category: str = "pothole",
        expected_priority: str = "medium",
    ) -> dict[str, str]:
        return {
            "image_path": image_path,
            "expected_category": expected_category,
            "expected_priority": expected_priority,
            "source_url": "https://commons.wikimedia.org/wiki/File:sample.jpg",
            "license": "CC BY 4.0",
            "creator": "Test author",
            "title": "Test image",
            "tags": "",
        }

    def test_correct_and_incorrect_classifications_are_scored(self) -> None:
        self.make_image("first.png")
        self.make_image("second.png")
        self.make_image("third.png")
        manifest = self.write_manifest(
            [
                self.sample_row("images/first.png", "pothole"),
                self.sample_row("images/second.png", "pothole"),
                self.sample_row("images/third.png", "damaged_sidewalk"),
            ]
        )
        samples = runner.load_manifest(manifest)
        predictions = iter(
            [
                runner.Prediction("pothole", 0.91),
                runner.Prediction("stray_dogs", 0.62),
                runner.Prediction("damaged_sidewalk", 0.88),
            ]
        )
        rows = runner.evaluate(samples, lambda _sample: next(predictions), "mock")
        summary, class_metrics = runner.calculate_metrics(rows)
        pothole = next(item for item in class_metrics if item["category"] == "pothole")

        self.assertAlmostEqual(summary["accuracy"], 2 / 3)
        self.assertAlmostEqual(pothole["precision"], 1.0)
        self.assertAlmostEqual(pothole["recall"], 0.5)
        self.assertAlmostEqual(pothole["f1_score"], 2 / 3)
        self.assertEqual(rows[1]["status"], "ok")
        self.assertEqual(rows[0]["confidence"], 0.91)

    def test_unrelated_class_is_counted_in_confusion_matrix(self) -> None:
        self.make_image()
        manifest = self.write_manifest(
            [self.sample_row(expected_category="unknown", expected_priority="not_applicable")]
        )
        rows = runner.evaluate(
            runner.load_manifest(manifest),
            lambda _sample: runner.Prediction("unknown", 0.8),
            "mock",
        )
        labels, matrix = runner.confusion_matrix(rows)

        self.assertEqual(matrix[labels.index("unknown")][labels.index("unknown")], 1)
        self.assertEqual(runner.calculate_metrics(rows)[0]["accuracy"], 1.0)

    def test_http_classifier_uses_mocked_json_response(self) -> None:
        image_path = self.make_image()
        sample = runner.Sample(
            "images/sample.png",
            "pothole",
            "medium",
            "https://example.test/source",
            "CC BY 4.0",
            "author",
            "title",
            "",
            image_path,
        )

        class FakeResponse:
            def __enter__(self) -> "FakeResponse":
                return self

            def __exit__(self, *_args: object) -> None:
                return None

            def read(self) -> bytes:
                return json.dumps(
                    {"success": True, "aiPredictedCategory": "pothole", "aiConfidence": 0.73, "severity": "medium", "suggestedPriority": "medium", "requiresManualSelection": False, "predictionId": "opaque"}
                ).encode()

        with patch("urllib.request.OpenerDirector.open", return_value=FakeResponse()):
            result = runner.http_predictor("https://classifier.test/predict")(sample)

        self.assertEqual(result, runner.Prediction("pothole", 0.73, "medium", "medium", False))

    def test_connection_errors_are_recorded_not_reported_as_success(self) -> None:
        self.make_image()
        manifest = self.write_manifest([self.sample_row()])

        def disconnected(_sample: runner.Sample) -> runner.Prediction:
            raise urllib.error.URLError("offline")

        rows = runner.evaluate(runner.load_manifest(manifest), disconnected, "real")

        self.assertEqual(rows[0]["status"], "connection_error")
        self.assertEqual(rows[0]["predicted_category"], runner.UNKNOWN_LABEL)
        self.assertEqual(runner.calculate_metrics(rows)[0]["accuracy"], 0.0)

    def test_http_errors_are_recorded_as_api_failures(self) -> None:
        self.make_image()
        manifest = self.write_manifest([self.sample_row()])

        def unavailable(_sample: runner.Sample) -> runner.Prediction:
            raise urllib.error.HTTPError(
                "https://classifier.test/predict",
                503,
                "Service unavailable",
                hdrs=None,
                fp=None,
            )

        rows = runner.evaluate(runner.load_manifest(manifest), unavailable, "real")

        self.assertEqual(rows[0]["status"], "http_error")
        self.assertIn("503", rows[0]["error"])
        self.assertEqual(runner.calculate_metrics(rows)[0]["accuracy"], 0.0)

    def test_invalid_classifier_category_is_recorded_as_invalid_response(self) -> None:
        self.make_image()
        manifest = self.write_manifest([self.sample_row()])
        rows = runner.evaluate(
            runner.load_manifest(manifest),
            lambda _sample: runner._response_category({"success": True, "aiPredictedCategory": "made_up", "aiConfidence": 0.9}),
            "real",
        )

        self.assertEqual(rows[0]["status"], "invalid_response")
        self.assertIn("unsupported category", rows[0]["error"])

    def test_invalid_manifest_path_and_corrupt_image_are_rejected(self) -> None:
        manifest = self.write_manifest([self.sample_row("../outside.png")])
        with self.assertRaisesRegex(ValueError, "stay inside"):
            runner.load_manifest(manifest)

        bad_path = self.root / "images" / "bad.png"
        bad_path.write_bytes(b"not an image")
        manifest = self.write_manifest([self.sample_row("images/bad.png")])
        with self.assertRaisesRegex(ValueError, "Invalid image"):
            runner.load_manifest(manifest)

    def test_duplicate_image_content_is_rejected(self) -> None:
        first = self.make_image("first.png")
        (self.root / "images" / "copy.png").write_bytes(first.read_bytes())
        manifest = self.write_manifest(
            [
                self.sample_row("images/first.png"),
                self.sample_row("images/copy.png"),
            ]
        )
        with self.assertRaisesRegex(ValueError, "Duplicate image content"):
            runner.load_manifest(manifest)

    def test_results_are_exported_to_separate_csv_files(self) -> None:
        self.make_image()
        manifest = self.write_manifest([self.sample_row()])
        rows = runner.evaluate(
            runner.load_manifest(manifest),
            lambda sample: runner.Prediction(sample.expected_category, 1.0),
            "mock",
        )
        output = self.root / "results"

        summary = runner.export_results(output, rows, "mock")

        self.assertEqual(summary["mode"], "mock")
        self.assertEqual(
            {path.name for path in output.iterdir()},
            {"per_image.csv", "class_metrics.csv", "confusion_matrix.csv", "summary.csv"},
        )
        with (output / "per_image.csv").open(encoding="utf-8-sig", newline="") as results:
            self.assertEqual(next(csv.DictReader(results))["mode"], "mock")

    def test_unknown_response_is_not_transport_failure(self):
        value = runner._response_category({"success": True, "aiPredictedCategory": None,
            "aiConfidence": 0.95, "severity": "unknown", "suggestedPriority": None,
            "requiresManualSelection": True, "predictionId": "ignored"})
        self.assertEqual(value.category, "unknown")
        self.assertTrue(value.requires_manual_selection)
        self.assertEqual(value.priority, "")

    def test_low_confidence_priority_must_be_suppressed(self):
        with self.assertRaisesRegex(ValueError, "priority suppression"):
            runner._response_category({"success": True, "aiPredictedCategory": "garbage",
                "aiConfidence": 0.5, "severity": "high", "suggestedPriority": "high",
                "requiresManualSelection": True})

    def test_live_mode_requires_explicit_single_case_and_privacy(self):
        self.make_image()
        manifest = self.write_manifest([self.sample_row()])
        with patch.object(runner, "http_predictor") as predict:
            code = runner.main(["--manifest", str(manifest), "--endpoint", "https://classifier.test/ai/predict"])
        self.assertEqual(code, 2)
        predict.assert_not_called()


if __name__ == "__main__":
    unittest.main()

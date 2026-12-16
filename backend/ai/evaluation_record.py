"""Record one explicitly authorized, privacy-cleared image via the local AI API.

No bulk mode or automatic retry. Run with --help for required arguments.
"""
import argparse
import hashlib
import json
import time
import urllib.error
import urllib.request
import uuid
from pathlib import Path

from PIL import Image
from fastapi import HTTPException

from backend.ai.evaluation import LABELS, SEVERITIES, load_rows, validate_rows
from backend.ai.gemini_service import MAX_IMAGE_BYTES
from backend.ai.live_preview_check import AUTH, BASE, sign_in
from backend.ai.routes import sanitize_image

MIME = {"JPEG": "image/jpeg", "PNG": "image/png", "WEBP": "image/webp"}
DEFAULT_RESULTS = "backend/private/ai-evaluation/results.jsonl"


def read_image(path):
    with Path(path).open("rb") as stream:
        data = stream.read(MAX_IMAGE_BYTES + 1)
    if not data or len(data) > MAX_IMAGE_BYTES:
        raise ValueError("Image must be non-empty and at most 5 MiB")
    import io
    with Image.open(io.BytesIO(data)) as image:
        mime = MIME.get(image.format)
    if mime is None:
        raise ValueError("Unsupported image format")
    # Validate locally before contacting the endpoint. Original bytes are sent
    # only to the localhost backend; that endpoint sanitizes before Gemini.
    try:
        sanitize_image(data, mime)
    except HTTPException:
        raise ValueError("Image failed content validation") from None
    return data, mime


def request_prediction(token, image, mime):
    boundary = uuid.uuid4().hex
    body = (("--" + boundary + "\r\n"
             'Content-Disposition: form-data; name="image"; filename="evaluation-image"\r\n'
             "Content-Type: " + mime + "\r\n\r\n").encode()
            + image + ("\r\n--" + boundary + "--\r\n").encode())
    request = urllib.request.Request(BASE + "/ai/predict", data=body,
        headers={"Content-Type": "multipart/form-data; boundary=" + boundary,
                 "Authorization": "Bearer " + token})
    try:
        with urllib.request.urlopen(request, timeout=90) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as exc:
        return exc.code, {}


def make_row(case_id, digest, expected, severity, status, body, latency):
    row = {"caseId": case_id, "imageSha256": digest,
           "expectedCategory": expected, "expectedSeverity": severity,
           "httpStatus": status, "latencySeconds": latency}
    if status == 200:
        if body.get("success") is not True or "aiPredictedCategory" not in body:
            raise ValueError("Unexpected successful API response")
        row.update(predictedCategory=(body["aiPredictedCategory"]
                                      if body["aiPredictedCategory"] is not None else "unknown"),
                   confidence=body.get("aiConfidence"),
                   severity=body.get("severity"),
                   suggestedPriority=body.get("suggestedPriority"),
                   requiresManualSelection=body.get("requiresManualSelection"))
    return row


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true")
    parser.add_argument("--privacy-cleared", action="store_true")
    parser.add_argument("--image", required=True)
    parser.add_argument("--case-id", required=True, help="Non-identifying unique case label")
    parser.add_argument("--expected", choices=LABELS, required=True)
    parser.add_argument("--expected-severity", choices=SEVERITIES)
    parser.add_argument("--results", default=DEFAULT_RESULTS)
    args = parser.parse_args()
    if not args.live or not args.privacy_cleared:
        parser.error("Both --live and --privacy-cleared are required")
    if not args.case_id.strip():
        parser.error("case ID cannot be empty")
    data, mime = read_image(args.image)
    digest = hashlib.sha256(data).hexdigest()
    path = Path(args.results)
    rows = load_rows(path)
    if any(r["caseId"] == args.case_id or r["imageSha256"] == digest for r in rows):
        parser.error("Duplicate case ID or identical image; no API request made")
    with urllib.request.urlopen(BASE + "/health", timeout=5) as response:
        health = json.load(response)
    if health.get("project") != "demo-rasd" or health.get("mode") != "local-integration":
        parser.error("Expected local demo backend")
    token = sign_in("9000000003")
    start = time.perf_counter()
    status, body = request_prediction(token, data, mime)
    row = make_row(args.case_id, digest, args.expected, args.expected_severity,
                   status, body, round(time.perf_counter() - start, 3))
    # Single operator only. Concurrent CLI processes are not supported.
    validate_rows(rows + [row])
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("a", encoding="utf-8") as stream:
        stream.write(json.dumps(row, allow_nan=False) + "\n")
    print(json.dumps({k: v for k, v in row.items() if k != "imageSha256"}, indent=2))
    print("Evaluation case recorded; no report created.")
    if status != 200:
        raise SystemExit(1)


if __name__ == "__main__":
    main()

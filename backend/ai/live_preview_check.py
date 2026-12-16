"""Explicit opt-in smoke check: one synthetic image sent to Gemini via local API."""
import argparse
import io
import json
import time
import urllib.request
import urllib.error
import uuid

from PIL import Image, ImageDraw

BASE = "http://127.0.0.1:8000"
AUTH = "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-api-key"


def sign_in(national_id):
    payload = json.dumps({"email": national_id + "@rasd.invalid",
                          "password": "LocalDemo123!", "returnSecureToken": True}).encode()
    with urllib.request.urlopen(urllib.request.Request(
        AUTH, data=payload, headers={"Content-Type": "application/json"}), timeout=10) as response:
        return json.load(response)["idToken"]


def sample_image():
    image = Image.new("RGB", (640, 480), "#707070")
    draw = ImageDraw.Draw(image)
    draw.polygon([(170, 220), (210, 175), (320, 160), (420, 190),
                  (460, 255), (405, 310), (280, 330), (195, 280)],
                 fill="#252525", outline="#999999", width=8)
    draw.ellipse((240, 225, 370, 295), fill="#151515")
    draw.line((0, 100, 640, 100), fill="#eeeeee", width=8)
    buffer = io.BytesIO()
    image.save(buffer, "PNG")
    return buffer.getvalue()


def predict(token, image):
    boundary = uuid.uuid4().hex
    body = (("--" + boundary + "\r\n"
             'Content-Disposition: form-data; name="image"; filename="synthetic.png"\r\n'
             "Content-Type: image/png\r\n\r\n").encode() + image
            + ("\r\n--" + boundary + "--\r\n").encode())
    headers = {"Content-Type": "multipart/form-data; boundary=" + boundary}
    if token:
        headers["Authorization"] = "Bearer " + token
    request = urllib.request.Request(BASE + "/ai/predict", data=body, headers=headers)
    try:
        with urllib.request.urlopen(request, timeout=90) as response:
            return response.status, json.load(response)
    except urllib.error.HTTPError as exc:
        return exc.code, json.load(exc)


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--live", action="store_true", help="Authorize one real synthetic-image prediction")
    args = parser.parse_args()
    if not args.live:
        parser.error("--live is required to authorize the external request")

    with urllib.request.urlopen(BASE + "/health", timeout=5) as response:
        health = json.load(response)
    require(health.get("project") == "demo-rasd" and health.get("mode") == "local-integration",
            "Not the local demo backend")

    citizen = sign_in("9000000003")
    employee = sign_in("9000000001")
    image = sample_image()
    for label, token, data, expected in (
        ("Missing token", None, image, 401),
        ("Invalid token", "invalid", image, 401),
        ("Employee denied", employee, image, 403),
        ("Invalid image", citizen, b"not an image", 400),
    ):
        status, body = predict(token, data)
        require(status == expected, f"{label}: expected {expected}, got {status}")
        print("PASS:", label)

    start = time.perf_counter()
    status, body = predict(citizen, image)
    require(status == 200, f"Live prediction failed: HTTP {status}")
    require(body.get("success") is True, "Invalid success response")
    require(body.get("aiPredictedCategory") in
            ("pothole", "garbage", "damaged_sidewalk", "stray_dogs", None), "Invalid category")
    confidence = body.get("aiConfidence")
    require(type(confidence) in (float, int) and 0 <= confidence <= 1, "Invalid confidence")
    require(body.get("severity") in ("low", "medium", "high", "unknown"), "Invalid severity")
    manual = body["aiPredictedCategory"] is None or confidence < 0.70
    require(body.get("requiresManualSelection") is manual, "Manual fallback mismatch")
    expected_priority = None if manual or body["severity"] == "unknown" else body["severity"]
    require(body.get("suggestedPriority") == expected_priority, "Priority mismatch")
    require(isinstance(body.get("predictionId"), str) and len(body["predictionId"]) >= 32,
            "Missing prediction reference")
    require(body.get("predictionExpiresIn") == 600, "Invalid reference lifetime")
    print("PASS: Live authenticated prediction contract")
    print(json.dumps({k: v for k, v in body.items() if k != "predictionId"}, indent=2))
    print("Prediction reference received (not displayed)")
    print("Elapsed seconds:", round(time.perf_counter() - start, 2))
    print("Expected synthetic category: pothole; match:", body["aiPredictedCategory"] == "pothole")
    print("LIVE PREVIEW CHECK PASSED (5 checks; one provider request initiated)")


if __name__ == "__main__":
    main()

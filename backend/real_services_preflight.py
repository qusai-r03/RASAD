"""Non-mutating real service preflight; prints statuses, not credentials."""
import json
import os
import sys


def main():
    if os.getenv("FIRESTORE_EMULATOR_HOST") or os.getenv("FIREBASE_AUTH_EMULATOR_HOST"):
        raise SystemExit("Use a separate terminal without emulator environment variables.")
    required = ("LOCATIONIQ_API_KEY", "CLOUDINARY_CLOUD_NAME",
                "CLOUDINARY_API_KEY", "CLOUDINARY_API_SECRET")
    missing = [key for key in required if not os.getenv(key)]
    if missing:
        print(json.dumps({"missing_configuration": missing}, indent=2))
        return 2

    import cloudinary
    import cloudinary.api
    from google.cloud import firestore
    from backend.reports.routes import get_geographic_service

    results = {}
    try:
        db = firestore.Client(project="rasd-5896e")
        list(db.collection("employees").select(["cityId"]).limit(1).stream())
        results["firestore_read"] = "PASS"
    except Exception as exc:
        results["firestore_read"] = "FAIL: " + type(exc).__name__

    try:
        service = get_geographic_service()
        assignment = service.resolve(latitude=31.95, longitude=35.91)
        results["geographic_resolution"] = (
            "PASS: amman" if assignment.city_id == "amman" else "FAIL: unexpected city"
        )
    except Exception as exc:
        results["geographic_resolution"] = "FAIL: " + type(exc).__name__

    try:
        cloudinary.config(
            cloud_name=os.environ["CLOUDINARY_CLOUD_NAME"],
            api_key=os.environ["CLOUDINARY_API_KEY"],
            api_secret=os.environ["CLOUDINARY_API_SECRET"],
            secure=True,
        )
        response = cloudinary.api.ping()
        results["cloudinary_ping"] = (
            "PASS" if response.get("status") == "ok" else "FAIL: unexpected response"
        )
    except Exception as exc:
        results["cloudinary_ping"] = "FAIL: " + type(exc).__name__

    print(json.dumps(results, indent=2))
    return 0 if all(value.startswith("PASS") for value in results.values()) else 1


if __name__ == "__main__":
    sys.exit(main())

from backend.ai.schemas import ModelPrediction

# Provisional policy, not a calibrated probability threshold.
MIN_CONFIDENCE = 0.70


def public_prediction(prediction: ModelPrediction) -> dict:
    manual = prediction.category == "unknown" or prediction.confidence < MIN_CONFIDENCE
    severity = "unknown" if prediction.category == "unknown" else prediction.severity
    priority = None if manual or severity == "unknown" else severity
    return {
        "success": True,
        "aiPredictedCategory": None if prediction.category == "unknown" else prediction.category,
        "aiConfidence": prediction.confidence,
        "severity": severity,
        "suggestedPriority": priority,
        "requiresManualSelection": manual,
    }

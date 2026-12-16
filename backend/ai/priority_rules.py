from backend.ai.schemas import ModelPrediction

# Provisional policy, not a calibrated probability threshold.
MIN_CONFIDENCE = 0.70


def public_prediction(prediction: ModelPrediction) -> dict:
    manual = prediction.category == "unknown" or prediction.confidence < MIN_CONFIDENCE
    priority = None if manual or prediction.severity == "unknown" else prediction.severity
    return {
        "success": True,
        "aiPredictedCategory": None if prediction.category == "unknown" else prediction.category,
        "aiConfidence": prediction.confidence,
        "severity": prediction.severity,
        "suggestedPriority": priority,
        "requiresManualSelection": manual,
    }

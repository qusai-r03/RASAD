# Week 5 AI foundation (Member 3)

Development branch: qusai. Provider: Gemini API, replacing local model training.
Candidate model: gemini-3.5-flash-lite. SDK: google-genai 3.10.0.
A synthetic image smoke test on 2026-12-16 returned pothole, subjective
confidence 0.95, medium severity, 2.71 seconds and 1264 total tokens.
This single observation is not an accuracy measurement or proof of free quota.

## Proposed category contract (team coordination pending)

pothole, garbage, damaged_sidewalk, stray_dogs. The provider may also return
unknown; that is not a valid submitted complaint category. Week 4 still uses
street_light and water_leak in several validators; do not remove legacy support
or switch shared category validators until the team agrees on compatibility.

Preserve aiPredictedCategory, citizenSelectedCategory and officialCategory.
Proposed additional fields: aiConfidence and suggestedPriority.
Official category and priority remain employee decisions.

## Security and scope

The standalone service is not registered as a route. It does not write to
Firestore, send user data automatically or change Week 4 workflows.
GEMINI_API_KEY is supplied through the backend process environment only.
RASD_GEMINI_MODEL optionally selects a model; verify free-tier availability
before use. Never commit the key. Use synthetic or privacy-cleared images only;
review provider terms before enabling real citizen images.
The API layer must validate actual image content, authenticate active citizens,
apply quota protections, and bind prediction results to the submitted image
and account rather than trusting arbitrary client-supplied AI fields.
Priority policy, manual fallback, route registration and team integration
remain pending. The model confidence is uncalibrated.

## Local unit tests (mocked provider, no live requests)

    python -m unittest backend.ai.test_ai_service -v

References:
- https://ai.google.dev/gemini-api/docs/image-understanding
- https://ai.google.dev/gemini-api/docs/structured-output
- https://ai.google.dev/gemini-api/terms

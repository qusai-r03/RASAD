# Weeks 5–6 integrated AI reporting client

This merges Member 1's Flutter work with the reviewed Member 2/3 backend candidate. Existing report categories and map/route-check remain intact. The mock preview constructor stays isolated and cannot enter the actual submission path.

## Enable only after backend acceptance
- Hosted: deploy the reviewed backend commit; set server-only GEMINI_API_KEY and RASD_ENABLE_HOSTED_AI=true after checks. Never place keys in Flutter.
- Launch Flutter with `--dart-define=ENABLE_AI_PREDICTION=true` in addition to the normal coordinated city architecture settings. The opt-in is disabled by default until the hosted endpoint is accepted.
- Local Chrome emulator preview: start the approved demo Firebase emulators and integration_preview backend; opt in to Gemini preview with RASD_ENABLE_GEMINI_PREVIEW=true and RASD_AI_DURABLE_PREVIEW=true, demo project and matching emulator hosts, server-side key only. Use Flutter demo settings `--dart-define=USE_FIREBASE_EMULATORS=true --dart-define=ENABLE_CITY_ARCHITECTURE=false --dart-define=ENABLE_CITY_REPORTS_PREVIEW=true --dart-define=ENABLE_CITY_OPERATIONS_PREVIEW=true --dart-define=ENABLE_REAL_SUBMISSION=true --dart-define=ENABLE_AI_PREDICTION=true`. Do not use real personal photos. Android emulator routes AI and report uploads to 10.0.2.2; Android cleartext and emulator setup must also be verified on target.
- Use manual reporting if AI is disabled. When enabled, the citizen may choose not to send the image for AI analysis.

## Contract
Both current and manual selections use the same four canonical keys. Existing historical reports remain readable. AI receives the actual original selected image bytes (after camera capture), and the GPS step uses an immutable snapshot of those same bytes. A valid server-issued receipt ID remains attached even when the citizen chooses a different category. It is not the citizen selection or the official category. Never send mock IDs to the backend. If the prediction expires before submission, return to category selection for a fresh decision. After an uncertain submission, keep the same receipt and location for safe retry. A rejected reference is never silently dropped or retried as a manual report; check My Reports before starting a new attempt. The server is the source of truth for receipt validation and idempotency.

## Acceptance still required
Run Flutter analyze/tests and real Android/Chrome integration with a privacy-cleared image, active citizen, and matching backend. Confirm receipt and stored AI/citizen/official categories separately, same image, explicit manual fallback, expiry, wrong-session rejection, lost response and retry. Real provider and Render deployment have not been performed by this merge. The route-check feature needs separate live map and routing acceptance.

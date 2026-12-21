# Weeks 5–6 integration and acceptance

## Phone recovery (FR-05)

On Android, use Forgot Password with a test account whose Firebase UID has both phone and password providers. The profile must have the matching verified phone, national ID, role and active status. An account without a verified link requires a separately authorized enrollment process. Editing a Firestore flag cannot link a Firebase provider.

The mobile client requests a Firebase SMS challenge and submits the typed code to Identity Platform with REAUTH. Only a Firebase ID token is sent to POST /auth/recovery-session. A 204 response means that the current account passed the profile and recent phone sign-in checks. The app checks again before sending the replacement password directly to Firebase. It keeps no refresh token and does not sign the default app in. Instant verification without a manual SMS challenge fails closed. The endpoint is an application check. Firebase controls password changes, including updates made outside this app.

Check on an authorized Android test device after deploying the matching backend. Verify a wrong code, cancellation, an expired session, and a successful reset followed by a fresh sign-in. Verify that the UID and role stay unchanged. Repeat for an authorized linked employee account once available. Never paste codes, phone numbers, passwords or tokens into logs. Android app key restrictions and native verification session compatibility must be checked on device.

## Predictions and reports

The AI adapter is based on [Member 3's branch at 0b29fcc](https://github.com/qusai-r03/RASAD/tree/0b29fcc21de16c11bb546e8bf960d02019c97efa/backend/ai). The server exposes POST /ai/predict only when RASD_ENABLE_HOSTED_AI=true. Configure GEMINI_API_KEY only in the backend environment, keep preview and emulator settings off, and confirm provider approval and quota before activation. Keep manual reporting available.

Use an approved test image. Send its original bytes to POST /reports/ along with the optional predictionId and the citizen's selected category. A fresh receipt must match the caller and image. The server stores the prediction, confidence, severity and suggested priority independently of the official category and actual priority. Firestore commits the report and receipt consumption together. An identical retry of a consumed request returns the existing report while the receipt exists. A conflicting or expired unused receipt requires explicit manual submission or a new prediction. Never silently resubmit without the ID. A Cloudinary upload may need reconciliation after an ambiguous transaction failure.

Confirm that a second account or different image cannot reuse the reference, a lost response does not duplicate a report, and the authorized employee can review the original prediction. Keep city assignment server-side and leave unverified areas empty. Verify actual coverage with approved boundaries before claiming neighborhood coverage.

## Rollout

Run tool/verify_member2.ps1 from the repository root after fetching dependencies. Deploy the reviewed commit manually to Render with hosted AI disabled initially. Check /health and verify that an unauthenticated POST /auth/recovery-session returns 401. Complete device checks before enabling AI. No new Firebase user, IAM grant or rules deployment is needed for the local tests.

[Firebase phone verification](https://firebase.google.com/docs/auth/flutter/phone-auth) · [Phone exchange](https://docs.cloud.google.com/identity-platform/docs/reference/rest/v1/accounts/signInWithPhoneNumber) · [Account update](https://docs.cloud.google.com/identity-platform/docs/reference/rest/v1/accounts/update)

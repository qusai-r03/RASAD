# Week 7–8: optional Android push delivery

The authenticated inbox remains the source of truth. Each newly committed notification
(from a report workflow transition or a qualifying saved-place alert) attempts a
best-effort Android push after the inbox transaction. A duplicate inbox event does not
send a second push. Failures do not roll back the report or inbox. There is no guaranteed
push retry; the next application refresh still loads the persisted inbox.

## Configuration

- Install backend requirements (Firebase Admin SDK 7.5+ supports FID addressing).
- Deploy the tested backend commit with existing Firebase credentials. Set
  `RASD_ENABLE_FCM=true` only when Android testing is ready. Firebase Cloud Messaging API
  and the existing service account's FCM send permission must be enabled for rasd-5896e.
- Run the Android app with `--dart-define=ENABLE_FCM=true` as well as the existing city and
  route flags. Chrome and emulator Firebase projects continue using the authenticated inbox.
- The Android client subscribes to Firebase installation registration before requesting an
  FID. It binds only for an authenticated citizen and renews on resume. A registration is
  valid for 30 days. Logout attempts authenticated removal and Firebase unregister.
- `PUT /me/push-device` and `DELETE /me/push-device` accept `{"fid":"<22-character FID>"}`
  with the current Firebase ID token. No caller-provided UID is accepted. One installation
  maps to one account; registration on a shared device replaces the earlier binding.
  FIDs must not be shared or logged. There is no independent proof-of-possession challenge.
- Lock-screen payload is generic and includes only `type: inbox`; opening it loads the
  current authorized citizen's inbox, not a report selected by an untrusted payload.
  Stale delivery can still occur after offline logout; no report data is sent in push.
- This feature is opt-in; no FCM activation is required for the existing web flow.

## Device acceptance (physical Android, production pilot accounts)

1. Sign in as a citizen and allow notifications; save a place and enable both preferences.
2. Sign in as a same-city employee on a different browser/device. Approve an eligible test
   report and change its status. Confirm the citizen inbox and a generic push are delivered.
3. Repeat with app foreground, background and closed. Tap a push to open the citizen inbox.
4. Disable each relevant setting in turn and repeat with a new test event; no corresponding
   push or inbox entry should be created. Verify a distant saved place does not alert.
5. Sign out, then sign in as another citizen or employee on the same Android installation.
   Verify new events for the first citizen do not open private details for the second.
6. Deny OS permissions, disconnect the device, and verify the app still works and loads
   the inbox after reconnecting. Confirm backend failures do not duplicate inbox events.

References:
- https://firebase.google.com/docs/cloud-messaging/flutter/client
- https://firebase.google.com/docs/reference/admin/python/firebase_admin.messaging

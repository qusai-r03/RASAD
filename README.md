# city_issue_reporter

A new Flutter project.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Learn Flutter](https://docs.flutter.dev/get-started/learn-flutter)
- [Write your first Flutter app](https://docs.flutter.dev/get-started/codelab)
- [Flutter learning resources](https://docs.flutter.dev/reference/learning-resources)

For help getting started with Flutter development, view the
[online documentation](https://docs.flutter.dev/), which offers tutorials,
samples, guidance on mobile development, and a full API reference.

## FCM Backend integration

The Android client has an FCM registration scaffold. `FcmService.register()`
explicitly registers the app instance; `registeredFids` and `unregisteredFids`
expose Firebase Installation ID (FID) lifecycle events. FIDs are not persisted
by the client, and this repository does not yet contain a backend registration
endpoint or notification-preferences contract.

Before integration, the backend must define an authenticated endpoint that
derives the account UID from a verified Firebase ID token rather than trusting
a client-supplied UID. It must define multi-device upsert/removal, account
switch/logout, reinstall, and account-deletion behavior. Do not write FIDs to
client preferences or directly to Firestore user profiles. See
`docs/member4/notification-contract.md` for current behavior and integration
decisions still requiring owner approval.

After that contract is approved, send to a device using the Firebase Admin
SDK's FID target. This illustrates the current Flutter route fields only; it
is not an approved production payload contract:

```python
message = messaging.Message(
    data={"type": "report_update", "reportId": validated_report_id},
    fid=fid,
)
messaging.send(message)
```

See [Firebase's FCM Admin SDK send documentation](https://firebase.google.com/docs/cloud-messaging/send/admin-sdk#send-messages-to-specific-devices).

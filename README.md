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

The Android client registers explicitly with `FcmService.register()`. Store IDs
received from `registeredFids` as Firebase Installation IDs (FIDs), and remove
them when received from `unregisteredFids`. Do not store them as legacy FCM
registration tokens. Send to a device using the Firebase Admin SDK's `fid`
target, for example:

```python
message = messaging.Message(
    data={"type": "report_update"},
    fid=fid,
)
messaging.send(message)
```

See [Firebase's FCM Admin SDK send documentation](https://firebase.google.com/docs/cloud-messaging/send/admin-sdk#send-messages-to-specific-devices).

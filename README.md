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

## Week 7–8 notification integration

The Android client listens for foreground messages and notification taps.
It waits for session restoration before routing a citizen to a report or map.
Web push is not configured. Android automatic registration remains disabled.

| Backend notification type | Accepted push alias | Target |
| --- | --- | --- |
| nearbyReport | nearby_alert | Shared map focused on reportId |
| reportStatus | report_update | Citizen report details |

Both forms require a valid reportId. The client ignores supplied destination
URLs. See [alert APIs](docs/member2/saved-places-and-alerts.md) for the
authenticated saved places, preferences and inbox endpoints. The Member 4
handoff documents reflect the source branch before integration.

The citizen routes use the authenticated /me APIs for saved places, inbox
and notification preferences. The home panel reloads after returning from
saved places or the inbox. Run without ENABLE_WEEK78_PREVIEW and use the
hosted Firebase project. The backend must include the alert routes and
allow the web origin and PUT/DELETE preflights. Server settings are authoritative.
Existing device-only preferences are not uploaded automatically.

Remaining work includes binding device registrations to verified sessions,
removing them on sign-out, and sending eligible notifications from the backend.
Verify push delivery on Android in foreground, background and cold-start scenarios.

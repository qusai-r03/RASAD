# Weeks 5–6 backend integration candidate

Parents: Member 3 `0b29fcc` and Member 2 `06faf4c`. This branch is a reviewed integration candidate, **not a hosted deployment**. Member 1's local AI UI work is not included until pushed. No changes to main or either member branch.

- Hosted startup registers report creation, shared map, sessions/recovery, correction and employee routes. AI registration requires `RASD_ENABLE_HOSTED_AI=true`. Local preview registers the map, session and AI routers.
- Prediction receipt persistence includes severity, atomic consumption, same-request idempotency and safe handling of uncertain image saves.
- New Flutter category selections and official review/edit writes use four keys: pothole, garbage, damaged_sidewalk, stray_dogs. The backend retains the two legacy manual-only submission categories for older clients. Existing legacy records remain readable; display status does not infer approval or confer authorization. Public map still requires approved reports.
- Report submission and location confirmation accept an optional opaque predictionId. Pass the identical original image and current citizen session, never silently drop the reference to retry. Manual fallback requires a deliberate user choice. Member 1 still owns the prediction call, expiry/session handling and confirmation UX.
- Shared map uses the same configured backend URL as report submission. Route checking remains opt-in.
- Render configuration keeps automatic deployment off. Before any manual deployment, verify the deployed branch/commit, Firebase project, provider approval and server-only secrets. Keep AI disabled for initial health/session checks; do not turn on real AI until the integrated client is ready for controlled acceptance.

## Verify without external services

From repository root with backend requirements installed:
```sh
python -m unittest backend.test_week56_integration
```
Run all backend test_* modules (mocked, no production credentials); emulator tests separately using the documented demo environment.
Flutter SDK required:
```sh
flutter pub get
flutter analyze
flutter test --no-pub --dart-define=ENABLE_CITY_ARCHITECTURE=false --dart-define=ENABLE_ROUTE_CHECK=true
```
The explicit city flag keeps existing legacy-mode widget fixtures deterministic. Also exercise hosted configuration and auth/report/map workflow on an authorized test device with the reviewed backend before accepting the release.

No real Gemini call, Firebase production write, Render deployment, actual mobile run or real-image evaluation is implied by this merge.

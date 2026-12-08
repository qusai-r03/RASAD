# City backend integration checkpoint

Source: Member 2 branch zahee, commit fd94ce8a34cbba0e67967a579365ccc032d1ed1f.
Imported backend files verbatim, including the previously missing auth routes, report router registration, dependencies and test suites.

Agreed geography policy: backend identifies supported Jordanian city; unknown/unsupported city is rejected rather than assigned arbitrarily; verified polygon areas only; unknown area remains null. Do not treat municipalityId as cityId in city authorization. Existing unassigned records remain accessible only to their owners under candidate rules.

Report creation currently writes pending status and medium priority; absent reviewStatus is handled as awaiting review by city preview. No invented AI or official category at submission. Keep audited review/operations rather than legacy direct edits.

Safety: this commit does not modify firebase.json, firestore.rules, candidate rules, Flutter flags, production data or deployments. Backend main.py still initializes real project IDs and government connections. Do not start it against production for local regression; use mocked unit tests first. No GeoJSON boundary file is included in this commit or source branch; configure an external verified file if required.

Remaining: run backend tests in a clean venv; verify Flutter submission URL and authentication, reconcile initial review fields with agreed SRS, test emulator end-to-end with a verified token and isolated services, coordinate city-only client/rules cutover after checking employee profiles and legacy report data. No claim of production readiness.

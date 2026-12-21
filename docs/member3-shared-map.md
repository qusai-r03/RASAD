# FR-14 • Shared map on qusai

Both authenticated roles open /map. The employee shortcut and both bottom bars use the same screen. This work is staged on the branch for joint deployment. No changes to Firestore rules or the shared deployment are required for local unit tests.

## Contract for Member 2

Register backend.reports.shared_map.router once, before any dynamic GET /reports/{id}. The branch already registers it in backend/main.py. GET /reports/map takes a Firebase bearer token and optionally an opaque after cursor. Verify revocation and the active citizens or employees profile on every request. Employees need an assigned city. Both roles see the same cross-city public data. Private report access remains separately authorized.

Only approved documents are queried. Return items and next (null at end), up to 250 documents per page. The server chooses corrected coordinates and area together. Invalid corrections are skipped. Only report ID, approval, official category, operational status, city, area, effective coordinates and calendar date are returned. Keep names of places server-controlled. No photo permission is established, so images, links, descriptions, identities and internal notes are omitted. Do not fall back to unrestricted Firestore reads.

## Joint verification before release

- Provide the matching HTTPS API base via RASD_API_URL at build time. The existing emulator configuration uses localhost on port 8000. Confirm connectivity from the target device and allowed origins for web.
- Check each role with approved, rejected and awaiting records. Change a status or correction, then tap refresh. Reloading replaces the complete list. No continuous subscription.
- Verify red pending, yellow in progress, green resolved, stacked reports, local search, filters and reset. Location is optional. Local report search stays on device. The globe action sends the entered place query to OpenStreetMap Nominatim. Map tiles use OpenStreetMap providers.
- Test failure and retry, denied GPS, a narrow phone, Arabic labels and session expiry. Confirm that images and private details are absent from both the network response and the pin sheet.
- Test multiple pages and measure reads on the shared dataset before release. The client downloads all approved pages on each reload and only builds visible markers. Check production tile and search provider capacity with the team.

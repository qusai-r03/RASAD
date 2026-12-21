# Member 3 • Categories, employee statistics and proximity

Branch candidate for coordinated rollout. Keep the current shared deployment unchanged until the API and Flutter builds agree. No migration or rules deployment is included.

## Q13–20 | Category inventory

- The current keys are pothole, garbage, damaged_sidewalk and stray_dogs. Flutter uses lib/models/report_categories.dart for selectors, submission, employee validation, Arabic labels and icons. FastAPI uses backend/reports/categories.py for creation, approval and edits. Unknown AI results require manual selection. No fallback assigns a fake severity or category.
- street_light and water_leak retain their own historical meanings in details, corrections, employee statistics and the read-only city audit. Do not remap old reports. Historical categories are unavailable for new decisions. Raw audit events stay intact.
- Inventory at d3930c9: hard-coded legacy lists were in the review draft, ReportService, submission and local submission services, category confirmation and local submission screens, official category preview, correction labels, ReportModel, area section, employee review/edit routes and city data audit. The older rules still contain historical lists in firestore.rules, firestore.legacy.rules, firestore.week4.backend-only.rules and firestore.city.{candidate,operations.candidate,review.candidate,edits.candidate,location.candidate,unified.candidate}.rules. Historical Week 4 docs and regression fixtures also contain old keys. Use the team's backend-only write path. Coordinate any rules or client cutover with Member 2. Do not enable direct writes.
- Before merging, align Member 1's camera workflow and Member 2's hosted routes. The branch enforces the four keys for new submissions, so old clients posting other values must be updated together. No new request fields or collections.

## Q21–32 | FR-21

City totals include every authorized report. Awaiting and rejected are separate from approved operational counts. Each area's total includes all reviews, while its rank and bar use approved counts only. Tied leaders are shown together. A valid corrected coordinate pair selects the corrected area exclusively. Without a verified area the report stays in city totals and approved city category rankings. Unknown official categories do not receive a vote. The legacy municipality view is separate from the city dashboard.

## Q86–105 | Member 2 handoff

Call backend.reports.proximity.nearby_reports(owner_id, reports, places) from the trusted approval handler, once per recipient. Supply current report mappings with reportId and reviewStatus, and adapt authorized saved records to SavedPlace(owner_id, place_id, Point(lat, lon, accuracy_m), enabled, radius_m=500). The saved-place service enforces the three-place limit. Invalid place construction raises ValueError. Skip malformed records individually. Do not accept owner IDs or approval states from an untrusted client.

Only approved reports qualify. Distances use point centers in metres. Radius includes its boundary. The closest qualifying enabled place wins, then its ID. Format only after comparison. Optional accuracy estimates in metres (accuracy or officialAccuracy if provided by the adapter) flag uncertain matches without widening the radius. Missing accuracy yields None. The helper deduplicates within one call. Member 2 must persist deduplication across retries by recipient and report ID before delivery. No push or Firestore write takes place here.

Shared acceptance still requires a coordinated app/backend build, approved test accounts and owned test records. Verify a correction across areas, a tie, unassigned area, rejection, all four classifications, and one nearby alert despite overlapping places after restart.

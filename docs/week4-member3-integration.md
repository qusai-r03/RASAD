# Week 4 — Member 3 integration handoff

Status: proposed contract, not a deployed API. Current qusai branch uses Firebase; do not assume Supabase migration is complete. Backend owner and history owner must agree on names and transitions before activation. The team has adopted City-Based Authorization + Area-Based Statistics; this supersedes municipality-based authorization after coordinated migration.

## Operations (logical interface, not existing endpoints)

| Operation | Client input | Trusted result |
|---|---|---|
| Review complaint | reportId, decision, officialCategory and priority for approval, rejectionReason for rejection, expected version | updated report and audit event |
| Correct location | reportId, correctedLatitude, correctedLongitude, reason, expected version | updated official location and audit event |
| Review correction request | requestId, reportId, decision, decisionReason, reopenResolved, expected version | updated request, any approved complaint change, audit events |
| Change resolution | reportId, targetStatus, expected version | updated report and audit event |

Derive actor UID, role, active employee cityId, timestamps, original values and request reason type on the server. Never trust client-supplied identity, cityId, areaId, old values or correction reason type. Match the stored report cityId to the authenticated employee cityId; missing or invalid assignments deny employee access. Area is not an authorization boundary. Never fall back to municipalityId. Verify active employee authorization to the report and request association on every operation. Require current-state/version checks; reject stale or repeated decisions. Return authoritative refreshed records after success.

## Validation and storage

- Initial review: awaiting_review (legacy pending or missing may be read as awaiting review), resolution pending. Approve requires one of pothole, garbage, street_light, water_leak and priority low/medium/high. Reject requires a nonblank reason. Approval does not advance resolution. Proposed policy: initial decisions terminal; no direct approved/rejected reversal.
- Normal resolution: approved reports only, pending -> in_progress -> resolved. Accept legacy spelling "in progress" on reads; agree on stored vocabulary with dashboard and map owners before writing.
- Correction request: pending -> accepted/rejected (agree on accepted vs approved naming). Rejection requires nonblank reason. Explicit reopening is allowed only when accepting a pending incorrect_status request linked to an approved resolved report. Proposed target in_progress. Acceptance alone does not change category or location; the actual approved correction must be validated and applied through a trusted operation as appropriate.
- Corrected GPS: finite latitude [-90,90], longitude [-180,180], at least one changed coordinate, nonblank reason. Preserve original submitted latitude/longitude, photo, description, AI prediction and citizen category. Use separate official coordinates. Re-evaluate city/area routing on the server using the approved geographic dataset. Same-city area correction may proceed only via the trusted correction operation. Cross-city or unknown-city results must not be automatically committed: require a separately authorized transfer/review process agreed by the team. Re-check the original city assignment at commit time; preserve original GPS and audit the before/after official location and assignment.
- Agree on field limits, canonical status values and actual database schema with Member 2. Do not synthesize AI predictions or assign unknown cities.

## Audit contract (Member 4)

Every successful official modification and correction decision must write an immutable audit event in the same trusted transaction as the state change. Suggested logical fields: reportId, requestId (when relevant), actorUid, action, oldValues, newValues, reason (when relevant), createdAt (server-generated), operationId. Suggested action names: complaint_approved, complaint_rejected, category_corrected, priority_changed, location_corrected, correction_accepted, correction_rejected, complaint_reopened, resolution_changed. Multiple affected records/events may belong to one operationId. No independent client audit write. No history on failed transactions. Access policy must prevent unauthorized reading or mutation.

## Flutter integration

- complaint_review_draft.dart: ComplaintReviewDraft / ComplaintLocationCorrectionDraft
- complaint_status_policy.dart: ComplaintStatusPolicy
- correction_review_logic.dart: CorrectionReviewLogic / CorrectionReviewDraft
- complaint_review_form.dart: onSubmit(ComplaintReviewDraft)
- location_correction_form.dart: onSubmit(ComplaintLocationCorrectionDraft); currently preview-only text
- correction_decision_form.dart: onSubmit(CorrectionReviewDraft); Member 1 can use this callback contract with real request details.

The current full details preview is enabled by ENABLE_WEEK4_REVIEW_PREVIEW=true. It does not persist Week 4 decisions. Week 3 legacy writes remain separate and are NOT a secure Week 4 transaction path. Do not expose the old single-field review path as a bypass after secure integration. Replace preview callbacks only after trusted operations and tests are available. Status policy is not yet enforced across every screen or backend.

## Required integration acceptance checks

- Unauthorized citizen, guest, suspended or wrong-city employee denied.
- Approval with invalid category/priority and rejection without reason denied.
- Original data unchanged; official location preserved separately.
- Stale/duplicate review and correction decisions denied, including concurrent attempts.
- Linked request identity and reason verified from stored record.
- Correct resolution sequence and eligible reopening only.
- Audit and update succeed together or both roll back.
- Citizen tracking, employee dashboard, approved-public-map visibility and statistics reflect committed results.
- No production deployment until team approval and emulator/staging tests.

## City integration requirements

- Use getEmployeeCityAssignment(employeeUid) for a single employee profile read; getEmployeeCityId, getEmployeeCityName and getEmployeeReports(cityId) remain public interfaces.
- The employee city profile and report geographic fields must be written by the trusted backend/migration, not by Flutter. cityName is an optional employee display label; report cityName is part of the target geographic data. A report may have a city without an area.
- All city reports count toward total and area statistics. Operational pending/in_progress/resolved count approved reports only; awaiting review and rejected have separate counters. approvedStatisticsCategory is the approved category source; no fallback. Missing reviewStatus/legacy pending reads as awaiting review unless migration establishes a verified prior review.
- Use the Member 1 employee_home_service.dart at integration. Maintain legacy screens until the coordinated cutover; do not use legacy municipality authorization in the new architecture.
- See city-authorization-candidate.md for the isolated rules and city-week4-cutover.md for remaining gates.

## Test evidence

At a069a9d the user reported 56/56 Week 4 automated tests passing. Earlier manual preview/integration tests were user-confirmed. No secure Week 4 backend or audit transaction is verified by those tests. At 67e5b3d the user reported 99/99 Flutter tests, 56/56 legacy rules tests and 51/51 candidate city rules tests passing (206 test cases across three suites, not a single integrated system). Run full regression suite after integration. No changes to main are made by this handoff.

# Week 4 — Qusai coordination (Member 3)

Scope: qusai only. No merge, rules deployment or production writes.

## Classification (Q02)
The model and review screen preserve independent aiPredictedCategory,
citizenSelectedCategory and officialCategory values. A legacy category
is displayed as a stored category with unverified source, not attributed
to AI or citizen selection. The current submission UI uses mock AI.
Member 2 must confirm the creation contract: persist the canonical citizen
selection independently; real AI prediction must come from a trusted
inference result, otherwise remain null. Never store the mock as real AI.
Existing records must not be backfilled by guessing.

## Location (Q09 / Q13 / Q16)
Existing locationProposals documents are immutable client submissions.
Employee details shows saved proposals, reason, actor and status.
This is not a completed official correction. No permission changes.
Proposed backend contract for Member 2 review: authenticate the employee,
check active same-city assignment and approved report, read the stored
proposal, validate coordinates through LocationIQ and approved area data,
reject unknown or cross-city assignment, preserve original latitude and
longitude, apply separate official coordinates and verified area (null
when unknown) with a fresh state check, and write an immutable audit event
in the same transaction. Agree on field names, endpoint, state transitions
and concurrency policy before wiring a client write. Member 4 must confirm
audit rendering for the new event. Never automatically transfer cities.

## Ghazal integration
No change to submitCorrectionRequest, decideCorrectionRequest, correction
decision fields, dashboard, router or evidence interfaces. Shared files
changed: report_service.dart (add read-only watchLocationProposals),
report_details_screen.dart (classification fallback and proposal display).
Preserve Ghazal's changes in correction sections during later merge.
Location proposal rules already restrict reads to active same-city employees.
Five widget tests added; run before marking tasks complete.

## Official location read contract (agreed field names)
Flutter reads officialLatitude, officialLongitude, officialAreaId and
officialAreaName independently of the original GPS and area. A valid pair
of official coordinates is required to display a correction. A null
corrected area is not replaced with the original area. These fields are
included in read snapshots only, never in the legacy write serializer.
This is read-side support, not proof of trusted application or authorization.
Await final endpoint, audit contract and explicit area semantics from Member 2.
Seven targeted tests added, pending local execution. No map or statistics
behavior changed; coordinate consumers need coordinated integration.

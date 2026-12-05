# Rule complexity follow-up

Ghazal reported 54/54 dashboard tests, 70/70 dashboard security tests on 8ab3284, with expression budget errors on negative report update cases at original line 244. Firebase limits evaluated expressions to 1000 per request. This patch dispatches by changed fields before running a single operation-specific validator, uses mutually exclusive audit create branches, and checks authorization/transition before comparing audit maps. It does not intentionally grant new permissions or alter client payloads. The previous 116 unified checks must pass again, and Ghazal must rerun her 70 checks with full emulator logs. Negative tests alone cannot establish that denial occurred for the intended reason.

Inspect logs for expression-limit errors, including after approved reports have lastAuditId and after reopening has lastCorrectionRequestId. A successful suite with expression-limit errors is not acceptance. Positive allowed operations must also pass. This is a candidate optimization, not proof of budget compliance or production readiness. No deployment or production migration.

Firebase limits: https://firebase.google.com/docs/firestore/security/rules-structure

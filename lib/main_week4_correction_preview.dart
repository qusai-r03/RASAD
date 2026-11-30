import 'package:flutter/material.dart';
import 'features/complaints/logic/correction_review_logic.dart';
import 'features/complaints/widgets/correction_decision_form.dart';

void main() => runApp(const MaterialApp(home: CorrectionPreview()));

class CorrectionPreview extends StatefulWidget {
  const CorrectionPreview({super.key});
  @override
  State<CorrectionPreview> createState() => _CorrectionPreviewState();
}

class _CorrectionPreviewState extends State<CorrectionPreview> {
  CorrectionReason _type = CorrectionReason.incorrectStatus;
  CorrectionReviewOutcome? _outcome;
  int _revision = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Week 4 Correction Review Preview')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Fictional correction request — no Firebase connection'),
            const Text('Citizen explanation: Please review the recorded information.'),
            DropdownButtonFormField<CorrectionReason>(
              key: ValueKey('type-$_revision'),
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Demo reason type'),
              items: CorrectionReason.values.map((type) =>
                DropdownMenuItem(value: type, child: Text(type.name))).toList(),
              onChanged: _outcome != null ? null : (type) {
                if (type != null) {
                  setState(() {
                    _type = type;
                    _revision++;
                  });
                }
              },
            ),
            CorrectionDecisionForm(
              key: ValueKey('request-$_revision'),
              requestId: 'COR-DEMO-001',
              reportId: 'CMP-DEMO-001',
              reasonType: _type,
              requestStatus: _outcome?.decision.name ?? 'pending',
              complaintReviewStatus: 'approved',
              complaintStatus: _outcome?.complaintStatus ?? 'resolved',
              onSubmit: (draft) async {
                final result = CorrectionReviewLogic.evaluate(
                  draft: draft,
                  currentRequestStatus: _outcome?.decision.name ?? 'pending',
                  linkedReportId: 'CMP-DEMO-001',
                  complaintReviewStatus: 'approved',
                  complaintStatus: 'resolved',
                );
                setState(() => _outcome = result);
              },
            ),
            if (_outcome case final result?) ...[
              Text('Decision: ${result.decision.name}'),
              Text('Proposed complaint status: ${result.complaintStatus}'),
              Text('Reopened: ${result.reopened}'),
              if (result.decisionReason != null)
                Text('Reason: ${result.decisionReason}'),
            ],
            TextButton(
              onPressed: () => setState(() {
                _outcome = null;
                _revision++;
              }),
              child: const Text('Reset preview'),
            ),
          ],
        ),
      ),
    ),
  );
}

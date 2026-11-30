import 'package:flutter/material.dart';
import 'features/complaints/logic/complaint_review_draft.dart';
import 'features/complaints/widgets/complaint_review_form.dart';

void main() => runApp(const MaterialApp(home: ReviewPreview()));

class ReviewPreview extends StatefulWidget {
  const ReviewPreview({super.key});
  @override
  State<ReviewPreview> createState() => _ReviewPreviewState();
}

class _ReviewPreviewState extends State<ReviewPreview> {
  ComplaintReviewDraft? _decision;
  int _revision = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Week 4 Review Preview')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const Text('Fictional report: CMP-W4-001'),
            const Text('AI prediction: garbage'),
            const Text('Citizen selection: pothole'),
            ComplaintReviewForm(
              key: ValueKey(_revision),
              reviewStatus: _decision?.decision ?? 'awaiting_review',
              complaintStatus: 'pending',
              onSubmit: (draft) async {
                setState(() => _decision = draft);
              },
            ),
            if (_decision != null) ...[
              Text('Decision: ${_decision!.decision}'),
              Text('Official category: ${_decision!.officialCategory ?? "Not assigned"}'),
              Text('Priority: ${_decision!.priority ?? "Unchanged"}'),
              if (_decision!.rejectionReason != null)
                Text('Reason: ${_decision!.rejectionReason}'),
            ],
            TextButton(
              onPressed: () => setState(() {
                _decision = null;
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

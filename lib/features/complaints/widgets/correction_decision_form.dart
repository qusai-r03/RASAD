import 'package:flutter/material.dart';
import '../logic/correction_review_logic.dart';

/// Reusable form for Member 1 integration. The callback must use trusted
/// backend operations when connected to real data.
class CorrectionDecisionForm extends StatefulWidget {
  final String requestId;
  final String reportId;
  final CorrectionReason reasonType;
  final String requestStatus;
  final String complaintReviewStatus;
  final String complaintStatus;
  final Future<void> Function(CorrectionReviewDraft) onSubmit;
  final bool isPreview;

  const CorrectionDecisionForm({
    super.key,
    required this.requestId,
    required this.reportId,
    required this.reasonType,
    required this.requestStatus,
    required this.complaintReviewStatus,
    required this.complaintStatus,
    required this.onSubmit,
    this.isPreview = true,
  });

  @override
  State<CorrectionDecisionForm> createState() => _CorrectionDecisionFormState();
}

class _CorrectionDecisionFormState extends State<CorrectionDecisionForm> {
  bool _reopen = false;
  bool _busy = false;
  bool _saving = false;
  bool _completed = false;
  String? _error;

  bool get _canReview =>
      !_completed && widget.requestStatus == 'pending';

  bool get _canReopen =>
      widget.reasonType == CorrectionReason.incorrectStatus &&
      widget.complaintReviewStatus == 'approved' &&
      widget.complaintStatus.trim().toLowerCase() == 'resolved';

  Future<void> _decide(CorrectionDecision decision) async {
    if (_busy || !_canReview) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final requestId = widget.requestId;
    final reportId = widget.reportId;
    try {
      final reason = await showDialog<String>(
        context: context,
        builder: (_) => _DecisionDialog(
          decision: decision,
          reopen: decision == CorrectionDecision.accepted && _reopen && _canReopen,
        ),
      );
      if (!mounted || reason == null || !_canReview ||
          widget.requestId != requestId || widget.reportId != reportId) {
        return;
      }
      final draft = CorrectionReviewDraft(
        requestId: requestId,
        reportId: reportId,
        reasonType: widget.reasonType,
        decision: decision,
        decisionReason: reason.isEmpty ? null : reason,
        reopenResolved: decision == CorrectionDecision.accepted && _reopen && _canReopen,
      );
      CorrectionReviewLogic.evaluate(
        draft: draft,
        currentRequestStatus: widget.requestStatus,
        linkedReportId: widget.reportId,
        complaintReviewStatus: widget.complaintReviewStatus,
        complaintStatus: widget.complaintStatus,
      );
      setState(() => _saving = true);
      await widget.onSubmit(draft);
      if (!mounted || widget.requestId != requestId) return;
      setState(() => _completed = true);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(widget.isPreview
            ? 'Preview correction decision recorded locally.'
            : 'Correction decision saved.'),
      ));
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Unable to process correction. Check permissions or connection.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _saving = false;
        });
      }
    }
  }

  @override
  void didUpdateWidget(covariant CorrectionDecisionForm oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.requestId != widget.requestId ||
        oldWidget.reportId != widget.reportId) {
      _completed = false;
      _reopen = false;
      _error = null;
    }
    if (!_canReopen) _reopen = false;
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && _canReview;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Correction Request Review',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (widget.isPreview) const Text('Preview only — no database writes.'),
            Text('Request: ${widget.requestId}'),
            Text('Complaint: ${widget.reportId}'),
            Text('Reason type: ${widget.reasonType.name}'),
            Text('Request status: ${widget.requestStatus}'),
            Text('Complaint review: ${widget.complaintReviewStatus}'),
            Text('Complaint status: ${widget.complaintStatus}'),
            if (_canReopen)
              CheckboxListTile(
                key: const Key('reopen-complaint'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Reopen resolved complaint on acceptance'),
                subtitle: const Text('Proposed status: in_progress'),
                value: _reopen,
                onChanged: enabled ? (value) => setState(() => _reopen = value ?? false) : null,
              ),
            if (_error != null)
              Text(_error!, key: const Key('correction-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (!_canReview) const Text('This request is no longer awaiting review.'),
            ElevatedButton(
              key: const Key('accept-correction'),
              onPressed: enabled ? () => _decide(CorrectionDecision.accepted) : null,
              child: const Text('Accept correction'),
            ),
            OutlinedButton(
              key: const Key('reject-correction'),
              onPressed: enabled ? () => _decide(CorrectionDecision.rejected) : null,
              child: const Text('Reject correction'),
            ),
            if (_saving) const LinearProgressIndicator(),
          ],
        ),
      ),
    );
  }
}

class _DecisionDialog extends StatefulWidget {
  final CorrectionDecision decision;
  final bool reopen;
  const _DecisionDialog({required this.decision, required this.reopen});

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rejecting = widget.decision == CorrectionDecision.rejected;
    return AlertDialog(
      title: Text(rejecting ? 'Confirm rejection' : 'Confirm acceptance'),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.reopen
                ? 'The resolved complaint will be proposed for reopening.'
                : 'Complaint resolution status will remain unchanged.'),
            TextFormField(
              key: const Key('correction-decision-reason'),
              controller: _reason,
              maxLines: 3,
              decoration: InputDecoration(labelText: rejecting
                  ? 'Rejection reason (required)' : 'Decision note (optional)'),
              validator: (value) => rejecting && (value?.trim().isEmpty ?? true)
                  ? 'Enter a rejection reason.' : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          key: const Key('confirm-correction'),
          onPressed: () {
            if (_form.currentState!.validate()) {
              Navigator.pop(context, _reason.text.trim());
            }
          },
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

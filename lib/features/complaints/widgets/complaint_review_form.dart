import '../../../models/report_categories.dart';
import 'package:flutter/material.dart';
import '../logic/complaint_review_draft.dart';

/// Week 4 review form. The callback must perform a single trusted operation.
/// No database writes or authorization decisions are made here.
class ComplaintReviewForm extends StatefulWidget {
  final String reviewStatus;
  final String complaintStatus;
  final String? initialCategory;
  final String? initialPriority;
  final Future<void> Function(ComplaintReviewDraft) onSubmit;
  final bool isPreview;

  const ComplaintReviewForm({
    super.key,
    required this.reviewStatus,
    required this.complaintStatus,
    required this.onSubmit,
    this.initialCategory,
    this.initialPriority,
    this.isPreview = true,
  });

  @override
  State<ComplaintReviewForm> createState() => _ComplaintReviewFormState();
}

class _ComplaintReviewFormState extends State<ComplaintReviewForm> {
  String? _category;
  String? _priority;
  bool _busy = false;
  bool _isSubmitting = false;
  String? _error;

  bool get _canReview =>
      (widget.reviewStatus == 'pending' ||
      widget.reviewStatus == 'awaiting_review') &&
      (widget.isPreview || widget.complaintStatus == 'pending');

  @override
  void initState() {
    super.initState();
    _category = ComplaintReviewDraft.categories.contains(widget.initialCategory)
        ? widget.initialCategory : null;
    _priority = ComplaintReviewDraft.priorities.contains(widget.initialPriority)
        ? widget.initialPriority : null;
  }

  Future<void> _review(bool approve) async {
    if (_busy || !_canReview) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final approval = ComplaintReviewDraft(
        decision: 'approved', officialCategory: _category, priority: _priority,
      );
      if (approve && approval.validate().isNotEmpty) {
        setState(() => _error = approval.validate().join('\n'));
        return;
      }
      final draft = await showDialog<ComplaintReviewDraft>(
        context: context,
        builder: (_) => _ReviewConfirmationDialog(
          approval: approve ? approval : null,
        ),
      );
      if (!mounted || draft == null || !_canReview) return;
      final errors = draft.validate();
      if (errors.isNotEmpty) {
        setState(() => _error = errors.join('\n'));
        return;
      }
      setState(() => _isSubmitting = true);
      await widget.onSubmit(draft);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(widget.isPreview
            ? 'Preview decision recorded locally.'
            : 'Review decision saved.'),
      ));
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'تعذّر حفظ القرار. تحقق من الصلاحيات والاتصال ثم أعد المحاولة.');
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _isSubmitting = false;
        });
      }
    }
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
            const Text('Complaint Review', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            if (widget.isPreview) const Text('Preview only — no database writes.'),
            Text('Review status: ${widget.reviewStatus}'),
            Text('Complaint status: ${widget.complaintStatus}'),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: const Key('review-category'),
              initialValue: _category,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Official category'),
              items: ComplaintReviewDraft.categories.map((value) =>
                DropdownMenuItem(
                  value: value,
                  child: Row(children: [
                    Icon(ReportCategories.icon(value), size: 20),
                    const SizedBox(width: 8),
                    Expanded(child: Text(ReportCategories.label(value))),
                  ]),
                )).toList(),
              onChanged: enabled ? (value) => setState(() => _category = value) : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('review-priority'),
              initialValue: _priority,
              decoration: const InputDecoration(labelText: 'Priority'),
              items: ComplaintReviewDraft.priorities.map((value) =>
                DropdownMenuItem(value: value, child: Text(value))).toList(),
              onChanged: enabled ? (value) => setState(() => _priority = value) : null,
            ),
            const SizedBox(height: 16),
            if (_error != null)
              Text(_error!, key: const Key('review-error'),
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
            if (!_canReview) const Text('This complaint has already been reviewed.'),
            ElevatedButton(
              key: const Key('review-approve'),
              onPressed: enabled ? () => _review(true) : null,
              child: const Text('Approve'),
            ),
            OutlinedButton(
              key: const Key('review-reject'),
              onPressed: enabled ? () => _review(false) : null,
              child: const Text('Reject'),
            ),
            if (_isSubmitting) const LinearProgressIndicator(key: Key('review-saving')),
          ],
        ),
      ),
    );
  }
}

class _ReviewConfirmationDialog extends StatefulWidget {
  final ComplaintReviewDraft? approval;
  const _ReviewConfirmationDialog({this.approval});

  @override
  State<_ReviewConfirmationDialog> createState() => _ReviewConfirmationDialogState();
}

class _ReviewConfirmationDialogState extends State<_ReviewConfirmationDialog> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final approval = widget.approval;
    return AlertDialog(
      title: Text(approval != null ? 'Confirm approval' : 'Confirm rejection'),
      content: approval != null
          ? Text('Official category: ${ReportCategories.label(approval.officialCategory)}\nPriority: ${approval.priority}\nComplaint status is unchanged.')
          : Form(
              key: _form,
              child: TextFormField(
                key: const Key('rejection-reason'),
                controller: _reason,
                decoration: const InputDecoration(labelText: 'Rejection reason'),
                maxLines: 3,
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Enter a rejection reason.' : null,
              ),
            ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          key: const Key('confirm-review'),
          onPressed: () {
            if (approval == null && !_form.currentState!.validate()) return;
            Navigator.pop(context, approval ?? ComplaintReviewDraft(
              decision: 'rejected', rejectionReason: _reason.text.trim(),
            ));
          },
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}

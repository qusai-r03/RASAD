import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

import '../logic/correction_review_logic.dart';

/// Reusable form for Member 1 integration.
/// The callback must use authorized backend operations.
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

  bool get _canReview => !_completed && widget.requestStatus == 'pending';

  bool get _canReopen =>
      widget.reasonType == CorrectionReason.incorrectStatus &&
      widget.complaintReviewStatus == 'approved' &&
      widget.complaintStatus.trim().toLowerCase() == 'resolved';

  // Arabic labels for correction reasons.
  String _reasonLabel(CorrectionReason reason) {
    switch (reason) {
      case CorrectionReason.incorrectCategory:
        return context.bi('التصنيف غير صحيح', 'Incorrect category');

      case CorrectionReason.incorrectStatus:
        return context.bi('حالة البلاغ غير صحيحة', 'Incorrect report status');

      case CorrectionReason.incorrectLocation:
        return context.bi('الموقع غير صحيح', 'Incorrect location');

      case CorrectionReason.other:
        return context.bi('سبب آخر', 'Other reason');
    }
  }

  // Arabic labels for correction request status.
  String _requestStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return context.bi('قيد الانتظار', 'Pending');

      case 'accepted':
        return context.bi('تم القبول', 'Accepted');

      case 'rejected':
        return context.bi('تم الرفض', 'Rejected');

      default:
        return context.bi('حالة غير معروفة', 'Unknown status');
    }
  }

  // Arabic labels for complaint review status.
  String _reviewStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'approved':
        return context.bi('تم الاعتماد', 'Approved');

      case 'awaiting_review':
      case 'pending':
        return context.bi('بانتظار المراجعة', 'Awaiting review');

      case 'rejected':
        return context.bi('مرفوض', 'Rejected');

      default:
        return context.bi('حالة غير معروفة', 'Unknown status');
    }
  }

  // Arabic labels for complaint workflow status.
  String _complaintStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return context.bi('قيد الانتظار', 'Pending');

      case 'in_progress':
        return context.bi('قيد الإصلاح', 'In progress');

      case 'resolved':
        return context.bi('تم الحل', 'Resolved');

      case 'rejected':
        return context.bi('مرفوض', 'Rejected');

      default:
        return context.bi('حالة غير معروفة', 'Unknown status');
    }
  }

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
          reopen:
              decision == CorrectionDecision.accepted && _reopen && _canReopen,
        ),
      );

      if (!mounted ||
          reason == null ||
          !_canReview ||
          widget.requestId != requestId ||
          widget.reportId != reportId) {
        return;
      }

      final draft = CorrectionReviewDraft(
        requestId: requestId,
        reportId: reportId,
        reasonType: widget.reasonType,
        decision: decision,
        decisionReason: reason.isEmpty ? null : reason,
        reopenResolved:
            decision == CorrectionDecision.accepted && _reopen && _canReopen,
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

      if (!mounted || widget.requestId != requestId) {
        return;
      }

      setState(() => _completed = true);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isPreview
                ? context.bi(
                    'تم تسجيل القرار محلياً في الوضع التجريبي.',
                    'Decision recorded locally in preview mode.',
                  )
                : context.bi(
                    'تم حفظ القرار بنجاح.',
                    'Decision saved successfully.',
                  ),
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = context.bi(
            'تعذر حفظ القرار. تحقق من الاتصال والصلاحيات.',
            'Unable to save the decision. Check connection and permissions.',
          );
        });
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

    if (!_canReopen) {
      _reopen = false;
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Text('$label: $value', textAlign: TextAlign.start),
    );
  }

  @override
  Widget build(BuildContext context) {
    final enabled = !_busy && _canReview;

    return Directionality(
      textDirection: Directionality.of(context),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.bi('مراجعة طلب التصحيح', 'Review correction request'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),

              const SizedBox(height: 8),

              if (widget.isPreview)
                Text(
                  context.bi(
                    'وضع تجريبي دون حفظ في قاعدة البيانات.',
                    'Preview mode without database writes.',
                  ),
                ),

              _infoRow(context.bi('رقم الطلب', 'Request ID'), widget.requestId),

              _infoRow(context.bi('رقم البلاغ', 'Report ID'), widget.reportId),

              _infoRow(
                context.bi('نوع الخطأ', 'Issue type'),
                _reasonLabel(widget.reasonType),
              ),

              _infoRow(
                context.bi('حالة الطلب', 'Request status'),
                _requestStatusLabel(widget.requestStatus),
              ),

              _infoRow(
                context.bi('حالة مراجعة البلاغ', 'Report review status'),
                _reviewStatusLabel(widget.complaintReviewStatus),
              ),

              _infoRow(
                context.bi('حالة البلاغ', 'Report status'),
                _complaintStatusLabel(widget.complaintStatus),
              ),

              if (_canReopen)
                CheckboxListTile(
                  key: const Key('reopen-complaint'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    context.bi(
                      'إعادة فتح البلاغ عند قبول الطلب',
                      'Reopen report upon acceptance',
                    ),
                  ),
                  subtitle: Text(
                    context.bi(
                      'الحالة المقترحة: قيد الإصلاح',
                      'Proposed status: In progress',
                    ),
                  ),
                  value: _reopen,
                  onChanged: enabled
                      ? (value) {
                          setState(() {
                            _reopen = value ?? false;
                          });
                        }
                      : null,
                ),

              if (_error != null)
                Text(
                  _error!,
                  key: const Key('correction-error'),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),

              if (!_canReview)
                Text(
                  context.bi(
                    'تم اتخاذ قرار بشأن هذا الطلب.',
                    'A decision has already been made.',
                  ),
                ),

              ElevatedButton(
                key: const Key('accept-correction'),
                onPressed: enabled
                    ? () => _decide(CorrectionDecision.accepted)
                    : null,
                child: Text(
                  context.bi('قبول طلب التصحيح', 'Accept correction request'),
                ),
              ),

              OutlinedButton(
                key: const Key('reject-correction'),
                onPressed: enabled
                    ? () => _decide(CorrectionDecision.rejected)
                    : null,
                child: Text(
                  context.bi('رفض طلب التصحيح', 'Reject correction request'),
                ),
              ),

              if (_saving) const LinearProgressIndicator(),
            ],
          ),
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

    return Directionality(
      textDirection: Directionality.of(context),
      child: AlertDialog(
        scrollable: true,

        title: Text(
          rejecting
              ? context.bi('تأكيد الرفض', 'Confirm rejection')
              : context.bi('تأكيد القبول', 'Confirm acceptance'),
        ),

        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.reopen
                    ? context.bi(
                        'سيتم إعادة فتح البلاغ عند تأكيد القرار بنجاح.',
                        'The report will reopen after the decision is confirmed.',
                      )
                    : context.bi(
                        'ستبقى حالة معالجة البلاغ دون تغيير.',
                        'The report status will remain unchanged.',
                      ),
              ),

              const SizedBox(height: 16),

              TextFormField(
                key: const Key('correction-decision-reason'),
                controller: _reason,
                maxLines: 3,
                maxLength: 500,
                textAlign: TextAlign.start,

                decoration: InputDecoration(
                  labelText: rejecting
                      ? context.bi(
                          'سبب الرفض (إجباري)',
                          'Rejection reason (required)',
                        )
                      : context.bi(
                          'ملاحظة القرار (اختيارية)',
                          'Decision note (optional)',
                        ),

                  alignLabelWithHint: true,

                  border: const OutlineInputBorder(),
                ),

                validator: (value) {
                  final text = value?.trim() ?? '';

                  if (rejecting && text.isEmpty) {
                    return context.bi(
                      'يرجى إدخال سبب الرفض.',
                      'Please enter a rejection reason.',
                    );
                  }

                  if (text.runes.length > 500) {
                    return context.bi(
                      'يجب ألا يتجاوز النص 500 حرف.',
                      'Text must not exceed 500 characters.',
                    );
                  }

                  return null;
                },
              ),
            ],
          ),
        ),

        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.bi('إلغاء', 'Cancel')),
          ),

          ElevatedButton(
            key: const Key('confirm-correction'),
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(context, _reason.text.trim());
              }
            },
            child: Text(context.bi('تأكيد', 'Confirm')),
          ),
        ],
      ),
    );
  }
}

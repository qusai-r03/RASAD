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
        return 'التصنيف غير صحيح';

      case CorrectionReason.incorrectStatus:
        return 'حالة البلاغ غير صحيحة';

      case CorrectionReason.incorrectLocation:
        return 'الموقع غير صحيح';

      case CorrectionReason.other:
        return 'سبب آخر';
    }
  }

  // Arabic labels for correction request status.
  String _requestStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return 'قيد الانتظار';

      case 'accepted':
        return 'تم القبول';

      case 'rejected':
        return 'تم الرفض';

      default:
        return 'حالة غير معروفة';
    }
  }

  // Arabic labels for complaint review status.
  String _reviewStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'approved':
        return 'تم الاعتماد';

      case 'awaiting_review':
      case 'pending':
        return 'بانتظار المراجعة';

      case 'rejected':
        return 'مرفوض';

      default:
        return 'حالة غير معروفة';
    }
  }

  // Arabic labels for complaint workflow status.
  String _complaintStatusLabel(String status) {
    switch (status.trim().toLowerCase()) {
      case 'pending':
        return 'قيد الانتظار';

      case 'in_progress':
        return 'قيد المعالجة';

      case 'resolved':
        return 'تم الحل';

      case 'rejected':
        return 'مرفوض';

      default:
        return 'حالة غير معروفة';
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
                ? 'تم تسجيل القرار محلياً في الوضع التجريبي.'
                : 'تم حفظ القرار بنجاح.',
          ),
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'تعذر حفظ القرار. تحقق من الاتصال والصلاحيات.';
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
      textDirection: TextDirection.rtl,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'مراجعة طلب التصحيح',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),

              const SizedBox(height: 8),

              if (widget.isPreview)
                const Text('وضع تجريبي دون حفظ في قاعدة البيانات.'),

              _infoRow('رقم الطلب', widget.requestId),

              _infoRow('رقم البلاغ', widget.reportId),

              _infoRow('نوع الخطأ', _reasonLabel(widget.reasonType)),

              _infoRow('حالة الطلب', _requestStatusLabel(widget.requestStatus)),

              _infoRow(
                'حالة مراجعة البلاغ',
                _reviewStatusLabel(widget.complaintReviewStatus),
              ),

              _infoRow(
                'حالة البلاغ',
                _complaintStatusLabel(widget.complaintStatus),
              ),

              if (_canReopen)
                CheckboxListTile(
                  key: const Key('reopen-complaint'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('إعادة فتح البلاغ عند قبول الطلب'),
                  subtitle: const Text('الحالة المقترحة: قيد المعالجة'),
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

              if (!_canReview) const Text('تم اتخاذ قرار بشأن هذا الطلب.'),

              ElevatedButton(
                key: const Key('accept-correction'),
                onPressed: enabled
                    ? () => _decide(CorrectionDecision.accepted)
                    : null,
                child: const Text('قبول طلب التصحيح'),
              ),

              OutlinedButton(
                key: const Key('reject-correction'),
                onPressed: enabled
                    ? () => _decide(CorrectionDecision.rejected)
                    : null,
                child: const Text('رفض طلب التصحيح'),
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
      textDirection: TextDirection.rtl,
      child: AlertDialog(
        scrollable: true,

        title: Text(rejecting ? 'تأكيد الرفض' : 'تأكيد القبول'),

        content: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.reopen
                    ? 'سيتم إعادة فتح البلاغ عند تأكيد القرار بنجاح.'
                    : 'ستبقى حالة معالجة البلاغ دون تغيير.',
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
                      ? 'سبب الرفض (إجباري)'
                      : 'ملاحظة القرار (اختيارية)',

                  alignLabelWithHint: true,

                  border: const OutlineInputBorder(),
                ),

                validator: (value) {
                  final text = value?.trim() ?? '';

                  if (rejecting && text.isEmpty) {
                    return 'يرجى إدخال سبب الرفض.';
                  }

                  if (text.runes.length > 500) {
                    return 'يجب ألا يتجاوز النص 500 حرف.';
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
            child: const Text('إلغاء'),
          ),

          ElevatedButton(
            key: const Key('confirm-correction'),
            onPressed: () {
              if (_form.currentState!.validate()) {
                Navigator.pop(context, _reason.text.trim());
              }
            },
            child: const Text('تأكيد'),
          ),
        ],
      ),
    );
  }
}

import '../../../core/l10n/ui_language.dart';
import '../logic/report_time.dart';

import 'package:flutter/material.dart';

import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';

enum ReportOperationsPart { action, timeline, notes }

class CityReportOperationsPanel extends StatefulWidget {
  final String reportId;
  final ReportModel report;
  final bool isEmployee;
  final ReportService service;
  final void Function(String) onChanged;
  final ReportOperationsPart part;
  const CityReportOperationsPanel({
    super.key,
    required this.reportId,
    required this.report,
    required this.isEmployee,
    required this.service,
    required this.onChanged,
    required this.part,
  });
  @override
  State<CityReportOperationsPanel> createState() =>
      _CityReportOperationsPanelState();
}

class _CityReportOperationsPanelState extends State<CityReportOperationsPanel> {
  bool _busy = false;
  Stream<List<EmployeeNote>>? _notes;

  @override
  void initState() {
    super.initState();
    if (widget.isEmployee && widget.part == ReportOperationsPart.notes) {
      _notes = widget.service.watchEmployeeNotes(widget.reportId);
    }
  }

  Future<void> _save(
    Future<void> Function() operation, {
    bool refresh = true,
  }) async {
    if (_busy) return;
    final id = widget.reportId;
    setState(() => _busy = true);
    try {
      await operation();
      if (!mounted) return;
      if (refresh) widget.onChanged(id);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.bi(
                'تعذّر الحفظ. تحقق من الاتصال والصلاحيات ثم أعد المحاولة.',
                'Unable to save. Check your connection and permissions, then try again.',
              ),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addNote() async {
    if (_busy || !widget.isEmployee) return;
    final reportId = widget.reportId;
    final text = await showDialog<String>(
      context: context,
      builder: (context) => const EmployeeNoteDialog(),
    );
    if (!mounted ||
        text == null ||
        widget.reportId != reportId ||
        !widget.isEmployee) {
      return;
    }
    await _save(
      () => widget.service.addEmployeeNote(reportId: reportId, text: text),
      refresh: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final approved = report.reviewStatus == 'approved';
    final canStart =
        approved && report.status == 'pending' && report.workStartedAt == null;
    final canResolve =
        approved &&
        report.status == 'in_progress' &&
        report.workStartedAt != null &&
        report.resolvedAt == null;
    final canConfirm =
        approved &&
        report.status == 'resolved' &&
        report.resolvedAt != null &&
        report.citizenConfirmedAt == null;
    if (widget.part == ReportOperationsPart.action) {
      if (widget.isEmployee && (canStart || canResolve)) {
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _save(
                    () => widget.service.updateComplaintStatus(
                      reportId: widget.reportId,
                      status: canStart ? 'in_progress' : 'resolved',
                    ),
                  ),
            icon: Icon(
              canStart ? Icons.play_arrow : Icons.check_circle_outline,
            ),
            label: Text(
              canStart
                  ? context.bi('بدء الإصلاح', 'Start working')
                  : context.bi('تم الحل', 'Mark as resolved'),
            ),
          ),
        );
      }
      if (!widget.isEmployee && canConfirm) {
        return SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _save(
                    () => widget.service.confirmComplaintResolution(
                      reportId: widget.reportId,
                    ),
                  ),
            icon: const Icon(Icons.check_circle_outline),
            label: Text(context.bi('تأكيد حل المشكلة', 'Confirm resolution')),
          ),
        );
      }
      return const SizedBox.shrink();
    }
    if (widget.part == ReportOperationsPart.notes) {
      if (!widget.isEmployee) return const SizedBox.shrink();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: _busy ? null : _addNote,
            icon: const Icon(Icons.add_comment_outlined),
            label: Text(context.bi('إضافة ملاحظة', 'Add note')),
          ),
          const SizedBox(height: 12),
          StreamBuilder<List<EmployeeNote>>(
            stream: _notes,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Text(
                  context.bi(
                    'تعذّر تحميل ملاحظات الموظفين.',
                    'Unable to load employee notes.',
                  ),
                );
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              if (snapshot.data!.isEmpty) {
                return Text(
                  context.bi(
                    'لا توجد ملاحظات للموظفين بعد.',
                    'No employee notes yet.',
                  ),
                );
              }
              return Column(
                children: [
                  for (final note in snapshot.data!)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.notes),
                      title: Text(note.text),
                      subtitle: Text(
                        note.createdAt == null
                            ? context.bi('جاري الحفظ…', 'Saving…')
                            : localizedReportTime(
                                note.createdAt!,
                                isArabic: context.isArabic,
                              ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      );
    }
    final events = <(String, DateTime)>[
      (context.bi('تم تقديم البلاغ', 'Complaint submitted'), report.createdAt),
      if (report.reviewedAt != null)
        (
          report.reviewStatus == 'rejected'
              ? context.bi('تم رفض البلاغ', 'Complaint rejected')
              : context.bi('اكتملت المراجعة', 'Review completed'),
          report.reviewedAt!,
        ),
      if (report.workStartedAt != null)
        (context.bi('بدأ الإصلاح', 'Work started'), report.workStartedAt!),
      if (report.resolvedAt != null)
        (context.bi('تم حل المشكلة', 'Marked as resolved'), report.resolvedAt!),
      if (report.citizenConfirmedAt != null)
        (
          context.bi('أكد المواطن حل المشكلة', 'Citizen confirmed resolution'),
          report.citizenConfirmedAt!,
        ),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.bi('مراحل البلاغ', 'Complaint timeline'),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 12),
        for (var index = 0; index < events.length; index++)
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 26,
                  child: Column(
                    children: [
                      Icon(
                        Icons.check_circle,
                        size: 20,
                        color: theme.colorScheme.primary,
                      ),
                      if (index < events.length - 1)
                        Expanded(
                          child: Container(
                            width: 2,
                            color: theme.colorScheme.outlineVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          events[index].$1,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          localizedReportTime(
                            events[index].$2,
                            isArabic: context.isArabic,
                          ),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (report.status == 'in_progress' && report.resolvedAt == null)
          Text(
            context.bi(
              'الحالة الحالية: قيد الإصلاح',
              'Current stage: In progress',
            ),
            style: theme.textTheme.bodySmall,
          ),
        if (widget.isEmployee)
          Text(
            context.bi(
              'التحديثات السابقة متاحة في سجل التعديلات.',
              'Earlier resolution cycles are available in Audit history.',
            ),
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
  }
}

/// Keep editable text outside the expanding report section's widget lifecycle.
class EmployeeNoteDialog extends StatefulWidget {
  const EmployeeNoteDialog({super.key});
  @override
  State<EmployeeNoteDialog> createState() => _EmployeeNoteDialogState();
}

class _EmployeeNoteDialogState extends State<EmployeeNoteDialog> {
  String _text = '';

  @override
  Widget build(BuildContext context) {
    final note = _text.trim();
    final valid = note.isNotEmpty && note.runes.length <= 500;
    return AlertDialog(
      title: Text(context.bi('إضافة ملاحظة داخلية', 'Add internal note')),
      content: SizedBox(
        width: 420,
        child: TextField(
          autofocus: true,
          maxLength: 500,
          minLines: 3,
          maxLines: 5,
          onChanged: (value) => setState(() {
            _text = value;
          }),
          decoration: InputDecoration(
            hintText: context.bi(
              'اكتب ملاحظة لفريق العمل',
              'Write an update for your team',
            ),
            border: const OutlineInputBorder(),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.bi('إلغاء', 'Cancel')),
        ),
        FilledButton(
          onPressed: valid ? () => Navigator.of(context).pop(note) : null,
          child: Text(context.bi('حفظ الملاحظة', 'Save note')),
        ),
      ],
    );
  }
}

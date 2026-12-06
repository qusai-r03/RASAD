import 'package:flutter/material.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';

/// Emulator integration of Member 4 operations with the audited service.
class CityReportOperationsPanel extends StatefulWidget {
  final String reportId;
  final ReportModel report;
  final bool isEmployee;
  final ReportService service;
  final void Function(String) onChanged;
  const CityReportOperationsPanel({super.key, required this.reportId,
    required this.report, required this.isEmployee, required this.service,
    required this.onChanged});
  @override
  State<CityReportOperationsPanel> createState() => _CityReportOperationsPanelState();
}

class _CityReportOperationsPanelState extends State<CityReportOperationsPanel> {
  final _note = TextEditingController();
  bool _busy = false;
  Stream<List<EmployeeNote>>? _notes;

  @override
  void initState() {
    super.initState();
    if (widget.isEmployee) _notes = widget.service.watchEmployeeNotes(widget.reportId);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save(Future<void> Function() operation, {bool refresh = true}) async {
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
          const SnackBar(content: Text('Unable to save operation.')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final report = widget.report;
    final approved = report.reviewStatus == 'approved';
    final canStart = approved && report.status == 'pending' && report.workStartedAt == null;
    final canResolve = approved && report.status == 'in_progress' &&
        report.workStartedAt != null && report.resolvedAt == null;
    final canConfirm = approved && report.status == 'resolved' &&
        report.resolvedAt != null && report.citizenConfirmedAt == null;
    final events = <(String, DateTime)>[
      ('Complaint submitted', report.createdAt),
      if (report.reviewedAt != null) ('Review completed', report.reviewedAt!),
      if (report.workStartedAt != null) ('Work started', report.workStartedAt!),
      if (report.resolvedAt != null) ('Marked as resolved', report.resolvedAt!),
      if (report.citizenConfirmedAt != null) ('Citizen confirmed resolution', report.citizenConfirmedAt!),
    ]..sort((a,b) => a.$2.compareTo(b.$2));
    return Card(child: Padding(padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Complaint operations — Demo'),
        if (widget.isEmployee && (canStart || canResolve))
          FilledButton(onPressed: _busy ? null : () => _save(() =>
            widget.service.updateComplaintStatus(reportId: widget.reportId,
              status: canStart ? 'in_progress' : 'resolved')),
            child: Text(canStart ? 'Start working' : 'Mark as resolved')),
        if (!widget.isEmployee && canConfirm)
          FilledButton(onPressed: _busy ? null : () => _save(() =>
            widget.service.confirmComplaintResolution(reportId: widget.reportId)),
            child: const Text('Confirm resolution')),
        const Text('Current complaint timeline'),
        for (final event in events)
          ListTile(title: Text(event.$1), subtitle: Text(event.$2.toLocal().toString())),
        if (widget.isEmployee) ...[
          const Text('Internal employee notes'),
          TextField(controller: _note, maxLength: 500, maxLines: 3, enabled: !_busy),
          FilledButton(onPressed: _busy ? null : () {
            final text = _note.text.trim();
            if (text.isEmpty) return;
            _save(() async {
              await widget.service.addEmployeeNote(reportId: widget.reportId, text: text);
              if (mounted) _note.clear();
            }, refresh: false);
          }, child: const Text('Save note')),
          StreamBuilder<List<EmployeeNote>>(stream: _notes, builder: (context, snapshot) {
            if (snapshot.hasError) return const Text('Unable to load notes.');
            if (!snapshot.hasData) return const LinearProgressIndicator();
            if (snapshot.data!.isEmpty) return const Text('No employee notes yet.');
            return Column(children: [for (final note in snapshot.data!)
              ListTile(title: Text(note.text), subtitle: Text(note.createdAt?.toLocal().toString() ?? 'Saving…'))]);
          }),
        ],
      ]),
    ));
  }
}

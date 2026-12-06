import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';
import '../widgets/city_audit_history_panel.dart';
import '../widgets/city_correction_requests_panel.dart';

class ReportDetailsScreen extends StatefulWidget {
  final String reportId;
  final bool isEmployee;

  const ReportDetailsScreen({
    super.key,
    required this.reportId,
    this.isEmployee = false,
  });

  @override
  State<ReportDetailsScreen> createState() => _ReportDetailsScreenState();
}

class _ReportDetailsScreenState extends State<ReportDetailsScreen> {
  final ReportService _reportService = ReportService();
  final TextEditingController _noteController = TextEditingController();

  late Future<ReportModel?> _reportFuture;
  Stream<List<EmployeeNote>>? _employeeNotes;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _reportFuture = _reportService.getReportById(widget.reportId);
    _setNotesStream();
  }

  @override
  void didUpdateWidget(covariant ReportDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.reportId != widget.reportId ||
        oldWidget.isEmployee != widget.isEmployee) {
      _reportFuture = _reportService.getReportById(widget.reportId);
      _noteController.clear();
      _setNotesStream();
    }
  }

  void _setNotesStream() {
    _employeeNotes = widget.isEmployee
        ? _reportService.watchEmployeeNotes(widget.reportId)
        : null;
  }

  @override
  void dispose() {
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _saveReportChange({
    required Future<void> Function(String reportId) save,
    required String failureMessage,
    bool refreshReport = true,
  }) async {
    if (_isSaving) return;

    final reportId = widget.reportId;
    setState(() => _isSaving = true);

    try {
      await save(reportId);

      if (!mounted || widget.reportId != reportId) return;

      if (refreshReport) {
        setState(() {
          _reportFuture = _reportService.getReportById(reportId);
        });
      }
    } catch (error) {
      debugPrint('$failureMessage: $error');

      if (!mounted || widget.reportId != reportId) return;

      final code = error is FirebaseException ? error.code : 'unexpected-error';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('$failureMessage ($code).')));
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
    }
  }

  Future<void> _saveEmployeeNote() async {
    if (!widget.isEmployee || _isSaving) return;

    final text = _noteController.text.trim();
    if (text.isEmpty || text.runes.length > 500) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a note between 1 and 500 characters.'),
        ),
      );
      return;
    }

    await _saveReportChange(
      save: (reportId) async {
        await _reportService.addEmployeeNote(reportId: reportId, text: text);

        if (mounted && widget.reportId == reportId && widget.isEmployee) {
          _noteController.clear();
        }
      },
      failureMessage: 'Unable to save employee note',
      refreshReport: false,
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year}';
  }

  Widget _detailRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              '$title:',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _buildComplaintHistory(ReportModel report) {
    final workStartedAt = report.workStartedAt;
    final resolvedAt = report.resolvedAt;
    final confirmedAt = report.citizenConfirmedAt;

    final events = <(String, DateTime)>[
      ('Complaint submitted', report.createdAt),
      if (workStartedAt != null) ('Work started', workStartedAt),
      if (resolvedAt != null) ('Marked as resolved', resolvedAt),
      if (confirmedAt != null) ('Citizen confirmed resolution', confirmedAt),
    ]..sort((first, second) => first.$2.compareTo(second.$2));

    final localizations = MaterialLocalizations.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Complaint History',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            for (final (label, timestamp) in events)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                subtitle: Text(
                  '${_formatDate(timestamp.toLocal())} · '
                  '${localizations.formatTimeOfDay(TimeOfDay.fromDateTime(timestamp.toLocal()))}',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmployeeNotes() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Employee Notes',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _noteController,
              enabled: !_isSaving,
              minLines: 2,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Internal note',
                helperText: 'Up to 500 characters',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: FilledButton(
                onPressed: _isSaving ? null : _saveEmployeeNote,
                child: const Text('Save note'),
              ),
            ),
            const SizedBox(height: 12),
            StreamBuilder<List<EmployeeNote>>(
              key: ValueKey(widget.reportId),
              stream: _employeeNotes,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  final error = snapshot.error;
                  final code = error is FirebaseException
                      ? error.code
                      : 'unexpected-error';

                  return Text('Unable to load employee notes ($code).');
                }

                final notes = snapshot.data;
                if (notes == null) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (notes.isEmpty) {
                  return const Text('No employee notes yet.');
                }

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final note in notes)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(note.text),
                        subtitle: Text(
                          note.createdAt == null
                              ? 'Saving…'
                              : _formatDate(note.createdAt!.toLocal()),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportDetails(ReportModel report) {
    final imageUrl = report.imageUrl;
    final isPending = report.status == 'pending';
    final confirmedAt = report.citizenConfirmedAt;
    final canUpdateStatus =
        widget.isEmployee &&
        report.reviewStatus == 'approved' &&
        (isPending || report.status == 'in_progress');
    final canConfirmResolution =
        !widget.isEmployee &&
        FirebaseAuth.instance.currentUser?.uid == report.citizenId &&
        report.status == 'resolved' &&
        confirmedAt == null;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (imageUrl != null && imageUrl.trim().isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              imageUrl,
              height: 220,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return const SizedBox(
                  height: 120,
                  child: Center(child: Text('Unable to load image')),
                );
              },
            ),
          ),
        const SizedBox(height: 20),
        Text(
          'Report #${report.reportId}',
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _detailRow('Category', report.category),
                _detailRow('Status', report.status),
                if (canUpdateStatus)
                  FilledButton(
                    onPressed: _isSaving
                        ? null
                        : () => _saveReportChange(
                            save: (reportId) =>
                                _reportService.updateComplaintStatus(
                                  reportId: reportId,
                                  status: isPending
                                      ? 'in_progress'
                                      : 'resolved',
                                ),
                            failureMessage: 'Unable to update complaint status',
                          ),
                    child: Text(
                      isPending ? 'Start working' : 'Mark as resolved',
                    ),
                  ),
                if (canConfirmResolution)
                  FilledButton(
                    onPressed: _isSaving
                        ? null
                        : () => _saveReportChange(
                            save: (reportId) => _reportService
                                .confirmComplaintResolution(reportId: reportId),
                            failureMessage: 'Unable to confirm resolution',
                          ),
                    child: const Text('Confirm resolution'),
                  ),
                if (confirmedAt != null)
                  _detailRow('Citizen confirmed', _formatDate(confirmedAt)),
                _detailRow('Priority', report.priority),
                _detailRow('Created', _formatDate(report.createdAt)),
                _detailRow('Description', report.description),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        const Text(
          'Location',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _detailRow('Latitude', report.latitude.toString()),
                _detailRow('Longitude', report.longitude.toString()),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        _buildComplaintHistory(report),
        if (ReportService.week4Preview) ...[
          const SizedBox(height: 16),
          CityCorrectionRequestsPanel(
            key: ValueKey(report.reportId),
            reportId: report.reportId,
            report: report,
            isEmployee: widget.isEmployee,
            service: _reportService,
            onReportChanged: (reportId) {
              if (!mounted || widget.reportId != reportId) return;
              setState(() {
                _reportFuture = _reportService.getReportById(reportId);
              });
            },
          ),
          if (widget.isEmployee)
            CityAuditHistoryPanel(
              key: ObjectKey(report),
              load: () => _reportService.loadReportAuditHistory(report.reportId),
            ),
        ],
        if (widget.isEmployee) ...[
          const SizedBox(height: 16),
          _buildEmployeeNotes(),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Report Details'), centerTitle: true),
      body: FutureBuilder<ReportModel?>(
        future: _reportFuture,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }

          if (snapshot.hasError) {
            return const Center(child: Text('Unable to load report details.'));
          }

          final report = snapshot.data;
          if (report == null) {
            return const Center(child: Text('Report not found.'));
          }

          return _buildReportDetails(report);
        },
      ),
    );
  }
}

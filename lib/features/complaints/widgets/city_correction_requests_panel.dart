import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';
import '../logic/correction_review_logic.dart';
import 'correction_decision_form.dart';


String _reportLabel(String value) {
  final words = value.trim().replaceAll('_', ' ').split(RegExp(r'\s+'));
  return words.where((word) => word.isNotEmpty)
      .map((word) => '${word[0].toUpperCase()}${word.substring(1)}')
      .join(' ');
}

/// Demo-only shared panel; Firestore rules enforce ownership and city access.
class CityCorrectionRequestsPanel extends StatefulWidget {
  final String reportId;
  final ReportModel report;
  final bool isEmployee;
  final ReportService service;
  final void Function(String) onReportChanged;
  const CityCorrectionRequestsPanel({super.key, required this.reportId,
    required this.report, required this.isEmployee, required this.service,
    required this.onReportChanged});
  @override
  State<CityCorrectionRequestsPanel> createState() => _CityCorrectionRequestsPanelState();
}

class _CityCorrectionRequestsPanelState extends State<CityCorrectionRequestsPanel> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();
  String _type = 'incorrect_status';
  bool _busy = false;
  late final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _requests;
  static const _types = {
    'incorrect_category': CorrectionReason.incorrectCategory,
    'incorrect_status': CorrectionReason.incorrectStatus,
    'incorrect_location': CorrectionReason.incorrectLocation,
    'other': CorrectionReason.other,
  };

  @override
  void initState() {
    super.initState();
    _requests = widget.service.watchCorrectionRequests(widget.reportId);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || !_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await widget.service.submitCorrectionRequest(
        reportId: widget.reportId, reasonType: _type, reason: _reason.text);
      if (!mounted) return;
      _reason.clear();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Correction request submitted.')));
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to submit correction request.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!widget.isEmployee) const Padding(padding: EdgeInsets.only(bottom: 12), child: Text('Tell us what needs to be corrected.')),
      if (!widget.isEmployee)
        Form(key: _form, child: Column(children: [
          DropdownButtonFormField<String>(
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Reason type', border: OutlineInputBorder()),
            items: _types.keys.map((type) => DropdownMenuItem(value: type, child: Text(_reportLabel(type)))).toList(),
            onChanged: _busy ? null : (value) { if (value != null) setState(() => _type = value); },
          ),
          TextFormField(controller: _reason, maxLength: 500, enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Explain the issue', border: OutlineInputBorder()),
            validator: (value) => value == null || value.trim().isEmpty ? 'Enter a reason.' : null),
          ElevatedButton(onPressed: _busy ? null : _submit, child: const Text('Submit correction request')),
        ])),
      StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
        stream: _requests,
        builder: (context, snapshot) {
          if (snapshot.hasError) return const Text('Unable to load correction requests.');
          if (!snapshot.hasData) return const LinearProgressIndicator();
          final requests = snapshot.data!;
          if (requests.isEmpty) return const Text('No correction requests.');
          return Column(children: requests.map((request) {
            final data = request.data();
            final type = _types[data['reasonType']];
            final status = data['status']?.toString() ?? 'unknown';
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(title: Text(data['reason']?.toString() ?? ''),
                subtitle: Text('${_reportLabel(data['reasonType']?.toString() ?? 'other')} — ${_reportLabel(status)}'),
                trailing: data['reopened'] == true ? const Text('Reopened') : null),
              if (data['decisionReason'] != null) Text('Decision note: ${data['decisionReason']}'),
              if (widget.isEmployee && type != null && status == 'pending')
                CorrectionDecisionForm(
                  key: ValueKey(request.id), requestId: request.id, reportId: widget.reportId,
                  reasonType: type, requestStatus: status,
                  complaintReviewStatus: widget.report.reviewStatus ?? 'awaiting_review',
                  complaintStatus: widget.report.status, isPreview: false,
                  onSubmit: (draft) async {
                    final reportId = widget.reportId;
                    await widget.service.decideCorrectionRequest(reportId: reportId,
                      requestId: request.id, decision: draft.decision.name,
                      decisionReason: draft.decisionReason, reopenResolved: draft.reopenResolved);
                    if (mounted) widget.onReportChanged(reportId);
                  },
                ),
            ]);
          }).toList());
        },
      ),
    ],
  );
}

import '../logic/report_time.dart';

import 'package:flutter/material.dart';

/// Read-only internal history. Refresh retrieves both atomic audit stores.
class CityAuditHistoryPanel extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() load;
  const CityAuditHistoryPanel({super.key, required this.load});

  @override
  State<CityAuditHistoryPanel> createState() => _CityAuditHistoryPanelState();
}

class _CityAuditHistoryPanelState extends State<CityAuditHistoryPanel> {
  late Future<List<Map<String, dynamic>>> _history;

  @override
  void initState() {
    super.initState();
    _history = widget.load();
  }

  String _format(Object? value) {
    if (value == null) return '—';
    final date = reportTime(value);
    return date == null ? value.toString() : arabicReportTime(date);
  }

  String _label(Map<String, dynamic> event) {
    final action = event['action'];
    final values = event['newValues'];
    if (action == 'correction_accepted' &&
        values is Map &&
        values['reopened'] == true) {
      return 'Correction accepted — complaint reopened';
    }
    return switch (action) {
      'complaint_approved' => 'Complaint approved',
      'complaint_rejected' => 'Complaint rejected',
      'priority_changed' => 'Priority changed',
      'category_corrected' => 'Official category corrected',
      'location_corrected' => 'Official location corrected',
      'resolution_changed' => 'Status changed',
      'citizen_confirmed' => 'Citizen confirmed resolution',
      'correction_accepted' => 'Correction accepted',
      'correction_rejected' => 'Correction rejected',
      _ => action?.toString() ?? 'Unknown event',
    };
  }

  Widget _event(Map<String, dynamic> event) {
    final rawOld = event['oldValues'];
    final rawNew = event['newValues'];
    final before = rawOld is Map ? rawOld : const {};
    final after = rawNew is Map ? rawNew : const {};
    final keys = {...before.keys, ...after.keys};
    return ListTile(
      title: Text(_label(event)),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_format(event['createdAt'])),
          if (event['actorUid'] != null) Text('Actor: ${event['actorUid']}'),
          if (event['reason'] != null) Text('Reason: ${event['reason']}'),
          for (final key in keys)
            if (before[key] != after[key])
              Text('$key: ${_format(before[key])} → ${_format(after[key])}'),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Internal audit history')),
              IconButton(
                tooltip: 'Refresh audit history',
                icon: const Icon(Icons.refresh),
                onPressed: () {
                  final future = widget.load();
                  setState(() {
                    _history = future;
                  });
                },
              ),
            ],
          ),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _history,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LinearProgressIndicator();
              }
              if (snapshot.hasError) {
                return const Text('تعذّر تحميل سجل التعديلات. حاول التحديث.');
              }
              final events = List<Map<String, dynamic>>.of(snapshot.data ?? [])
                ..sort((a, b) {
                  final left = reportTime(a['createdAt']);
                  final right = reportTime(b['createdAt']);
                  if (left == null) return right == null ? 0 : 1;
                  return right == null ? -1 : left.compareTo(right);
                });
              if (events.isEmpty) return const Text('No audit events yet.');
              return Column(children: events.map(_event).toList());
            },
          ),
        ],
      ),
    ),
  );
}

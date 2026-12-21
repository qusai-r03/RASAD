import '../logic/report_time.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Read-only location proposals, not applied corrections or audit events.
class LocationProposalsPanel extends StatefulWidget {
  final Stream<List<Map<String, dynamic>>> Function() watch;

  final Future<void> Function(String)? onValidate;
  final Future<void> Function(String)? onApply;

  const LocationProposalsPanel({
    super.key,
    required this.watch,
    this.onValidate,
    this.onApply,
  });

  @override
  State<LocationProposalsPanel> createState() => _LocationProposalsPanelState();
}

class _LocationProposalsPanelState extends State<LocationProposalsPanel> {
  late Stream<List<Map<String, dynamic>>> _proposals;
  bool _busy = false;

  Future<void> _run(String id, Future<void> Function(String) action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action(id);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تعذّر تنفيذ إجراء الموقع. تحقق من الصلاحيات وحدّث البلاغ.')));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmApply(String id) async {
    final action = widget.onApply;
    if (action == null || _busy) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply official location?'),
        content: const Text(
          'The original GPS will be preserved and an audit event recorded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Apply'),
          ),
        ],
      ),
    );

    if (!mounted || confirmed != true) return;
    await _run(id, action);
  }

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    try {
      _proposals = widget.watch();
    } catch (error) {
      _proposals = Stream<List<Map<String, dynamic>>>.error(error);
    }
  }

  String _value(Object? value) {
    if (value is Timestamp) return arabicReportTime(value.toDate());
    return value?.toString() ?? 'Not available';
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Location correction proposals'),
            const Text('Proposals do not change the official or original GPS.'),
            StreamBuilder<List<Map<String, dynamic>>>(
              stream: _proposals,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Column(
                    children: [
                      const Text('تعذّر تحميل اقتراحات الموقع.'),
                      TextButton(
                        onPressed: () => setState(_subscribe),
                        child: const Text('Retry proposals'),
                      ),
                    ],
                  );
                }
                if (!snapshot.hasData) {
                  return const LinearProgressIndicator();
                }
                final proposals = snapshot.data!;
                if (proposals.isEmpty) {
                  return const Text('No location proposals yet.');
                }
                return Column(
                  children: [
                    for (final proposal in proposals)
                      ListTile(
                        title: Text(
                          proposal['status'] == 'pending_geographic_validation'
                              ? 'Pending geographic validation'
                              : 'Proposal status: ${_value(proposal['status'])}',
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Original: ${_value(proposal['originalLatitude'])}, ${_value(proposal['originalLongitude'])}',
                            ),
                            Text(
                              'Proposed: ${_value(proposal['proposedLatitude'])}, ${_value(proposal['proposedLongitude'])}',
                            ),
                            Text('Reason: ${_value(proposal['reason'])}'),
                            Text('Actor: ${_value(proposal['actorUid'])}'),
                            Text(_value(proposal['createdAt'])),
                            if (proposal['validationOutcome'] != null)
                              Text(
                                'Validation: ${_value(proposal['validationOutcome'])}',
                              ),
                            if (proposal['status'] ==
                                    'pending_geographic_validation' &&
                                proposal['proposalId'] is String) ...[
                              if (proposal['validationOutcome'] == null &&
                                  widget.onValidate != null)
                                OutlinedButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _run(
                                          proposal['proposalId'] as String,
                                          widget.onValidate!,
                                        ),
                                  child: const Text('Validate location'),
                                ),
                              if (proposal['validationOutcome'] ==
                                      'validated_same_city' &&
                                  widget.onApply != null)
                                FilledButton(
                                  onPressed: _busy
                                      ? null
                                      : () => _confirmApply(
                                          proposal['proposalId'] as String,
                                        ),
                                  child: const Text('Apply official location'),
                                ),
                            ],
                          ],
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
}


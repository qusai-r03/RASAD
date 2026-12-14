import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

/// Read-only location proposals, not applied corrections or audit events.
class LocationProposalsPanel extends StatefulWidget {
  final Stream<List<Map<String, dynamic>>> Function() watch;

  const LocationProposalsPanel({super.key, required this.watch});

  @override
  State<LocationProposalsPanel> createState() => _LocationProposalsPanelState();
}

class _LocationProposalsPanelState extends State<LocationProposalsPanel> {
  late Stream<List<Map<String, dynamic>>> _proposals;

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
    if (value is Timestamp) return value.toDate().toLocal().toString();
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
                      const Text('Unable to load location proposals.'),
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
                            Text('Original: ${_value(proposal['originalLatitude'])}, ${_value(proposal['originalLongitude'])}'),
                            Text('Proposed: ${_value(proposal['proposedLatitude'])}, ${_value(proposal['proposedLongitude'])}'),
                            Text('Reason: ${_value(proposal['reason'])}'),
                            Text('Actor: ${_value(proposal['actorUid'])}'),
                            Text(_value(proposal['createdAt'])),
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

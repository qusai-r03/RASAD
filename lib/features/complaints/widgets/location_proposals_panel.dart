import '../../../core/l10n/ui_language.dart';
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'تعذّر تنفيذ إجراء الموقع. تحقق من الصلاحيات وحدّث البلاغ.',
              'Unable to complete location action. Check permissions and refresh the report.',
            ),
          ),
        ),
      );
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
        title: Text(
          context.bi('اعتماد الموقع الرسمي؟', 'Apply official location?'),
        ),
        content: Text(
          context.bi(
            'سيتم الاحتفاظ بالموقع الأصلي وتسجيل التعديل في السجل.',
            'The original GPS will be preserved and an audit event recorded.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.bi('إلغاء', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.bi('اعتماد', 'Apply')),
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
    if (value is Timestamp) {
      return localizedReportTime(value.toDate(), isArabic: context.isArabic);
    }
    return value?.toString() ?? context.bi('غير متوفر', 'Not available');
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.bi(
                'اقتراحات تصحيح الموقع',
                'Location correction proposals',
              ),
            ),
            Text(
              context.bi(
                'الاقتراحات لا تغير الموقع الرسمي أو الأصلي.',
                'Proposals do not change the official or original GPS.',
              ),
            ),
            StreamBuilder<List<Map<String, dynamic>>>(
              stream: _proposals,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Column(
                    children: [
                      Text(
                        context.bi(
                          'تعذّر تحميل اقتراحات الموقع.',
                          'Unable to load location proposals.',
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(_subscribe),
                        child: Text(
                          context.bi('إعادة المحاولة', 'Retry proposals'),
                        ),
                      ),
                    ],
                  );
                }
                if (!snapshot.hasData) {
                  return const LinearProgressIndicator();
                }
                final proposals = snapshot.data!;
                if (proposals.isEmpty) {
                  return Text(
                    context.bi(
                      'لا توجد اقتراحات لتصحيح الموقع بعد.',
                      'No location proposals yet.',
                    ),
                  );
                }
                return Column(
                  children: [
                    for (final proposal in proposals)
                      ListTile(
                        title: Text(
                          proposal['status'] == 'pending_geographic_validation'
                              ? context.bi(
                                  'بانتظار التحقق الجغرافي',
                                  'Pending geographic validation',
                                )
                              : context.bi(
                                  'حالة الاقتراح: ${_value(proposal['status'])}',
                                  'Proposal status: ${_value(proposal['status'])}',
                                ),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.bi(
                                'الموقع الأصلي: ${_value(proposal['originalLatitude'])}, ${_value(proposal['originalLongitude'])}',
                                'Original: ${_value(proposal['originalLatitude'])}, ${_value(proposal['originalLongitude'])}',
                              ),
                            ),
                            Text(
                              context.bi(
                                'الموقع المقترح: ${_value(proposal['proposedLatitude'])}, ${_value(proposal['proposedLongitude'])}',
                                'Proposed: ${_value(proposal['proposedLatitude'])}, ${_value(proposal['proposedLongitude'])}',
                              ),
                            ),
                            Text(
                              context.bi(
                                'السبب: ${_value(proposal['reason'])}',
                                'Reason: ${_value(proposal['reason'])}',
                              ),
                            ),
                            Text(
                              context.bi(
                                'منفذ الإجراء: ${_value(proposal['actorUid'])}',
                                'Actor: ${_value(proposal['actorUid'])}',
                              ),
                            ),
                            Text(_value(proposal['createdAt'])),
                            if (proposal['validationOutcome'] != null)
                              Text(
                                context.bi(
                                  'نتيجة التحقق: ${_value(proposal['validationOutcome'])}',
                                  'Validation: ${_value(proposal['validationOutcome'])}',
                                ),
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
                                  child: Text(
                                    context.bi(
                                      'التحقق من الموقع',
                                      'Validate location',
                                    ),
                                  ),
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
                                  child: Text(
                                    context.bi(
                                      'اعتماد الموقع الرسمي',
                                      'Apply official location',
                                    ),
                                  ),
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

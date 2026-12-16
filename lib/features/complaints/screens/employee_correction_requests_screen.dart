import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/config/city_runtime.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';
import '../widgets/correction_labels.dart';
import 'correction_request_details_screen.dart';

class EmployeeCorrectionRequestsScreen extends StatefulWidget {
  final String employeeUid;

  const EmployeeCorrectionRequestsScreen({
    super.key,
    required this.employeeUid,
  });

  @override
  State<EmployeeCorrectionRequestsScreen> createState() =>
      _EmployeeCorrectionRequestsScreenState();
}

class _CorrectionItem {
  final String requestId;
  final ReportModel report;
  final Map<String, dynamic> data;

  const _CorrectionItem({
    required this.requestId,
    required this.report,
    required this.data,
  });

  String get status => data['status']?.toString() ?? 'unknown';

  String get reasonType => data['reasonType']?.toString() ?? 'unknown';

  String get reason => data['reason']?.toString() ?? '';

  DateTime? get createdAt {
    final value = data['createdAt'];

    return value is Timestamp ? value.toDate() : null;
  }
}

class _EmployeeCorrectionRequestsScreenState
    extends State<EmployeeCorrectionRequestsScreen> {
  final ReportService _service = ReportService();

  late Future<List<_CorrectionItem>> _requests;

  String _filter = 'all';

  static const _filters = {
    'all': 'الكل',
    'pending': 'قيد الانتظار',
    'accepted': 'مقبولة',
    'rejected': 'مرفوضة',
  };

  static const _reasonLabels = {
    'incorrect_category': 'التصنيف غير صحيح',
    'incorrect_status': 'حالة البلاغ غير صحيحة',
    'incorrect_location': 'الموقع غير صحيح',
    'other': 'سبب آخر',
  };

  @override
  void initState() {
    super.initState();

    _requests = _loadRequests();
  }

  Future<List<_CorrectionItem>> _loadRequests() async {
    if (!CityRuntime.corrections) {
      throw StateError('Correction requests are disabled.');
    }

    final uid = FirebaseAuth.instance.currentUser?.uid;

    if (uid == null || uid != widget.employeeUid) {
      throw StateError('Employee session is unavailable.');
    }

    final cityId = await _service.getEmployeeCityId(uid);

    final reports = await _service.getEmployeeReports(cityId);

    final items = <_CorrectionItem>[];

    // Load correction requests only for reports
    // belonging to the employee's assigned city.
    const batchSize = 10;

    for (var i = 0; i < reports.length; i += batchSize) {
      final batch = reports.skip(i).take(batchSize);

      final results = await Future.wait(
        batch.map((report) async {
          final requests = await _service
              .watchCorrectionRequests(report.reportId)
              .first
              .timeout(const Duration(seconds: 20));

          return requests.map(
            (request) => _CorrectionItem(
              requestId: request.id,
              report: report,
              data: request.data(),
            ),
          );
        }),
      );

      for (final result in results) {
        items.addAll(result);
      }
    }

    final oldest = DateTime.fromMillisecondsSinceEpoch(0);

    items.sort(
      (a, b) => (b.createdAt ?? oldest).compareTo(a.createdAt ?? oldest),
    );

    return items;
  }

  Future<void> _refresh() async {
    if (!mounted) return;

    final future = _loadRequests();

    setState(() {
      _requests = future;
    });

    try {
      await future;
    } catch (_) {
      // The FutureBuilder displays the error state.
    }
  }

  String _statusLabel(String status) {
    switch (status) {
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

  Color _statusColor(String status) {
    switch (status) {
      case 'pending':
        return Colors.orange.shade800;

      case 'accepted':
        return Colors.green.shade700;

      case 'rejected':
        return Colors.red.shade700;

      default:
        return Colors.grey;
    }
  }

  Widget _requestCard(_CorrectionItem item) {
    final color = _statusColor(item.status);

    return Card(
      key: ValueKey('${item.report.reportId}-${item.requestId}'),

      margin: const EdgeInsets.only(bottom: 12),

      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,

              crossAxisAlignment: WrapCrossAlignment.center,

              children: [
                Text(
                  'بلاغ: ${item.report.reportId}',

                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),

                Chip(
                  label: Text(
                    _statusLabel(item.status),

                    style: TextStyle(color: color),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            Text(
              _reasonLabels[item.reasonType] ?? 'نوع خطأ غير معروف',

              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 8),

            Text('التصنيف: ${correctionReportCategory(item.report)}'),

            const SizedBox(height: 8),

            Text(
              item.reason.trim().isEmpty ? 'لا يوجد شرح' : item.reason,

              maxLines: 3,

              overflow: TextOverflow.ellipsis,
            ),

            const SizedBox(height: 12),

            const Divider(),

            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => CorrectionRequestDetailsScreen(
                      requestId: item.requestId,
                      report: item.report,
                    ),
                  ),
                );

                if (mounted) {
                  await _refresh();
                }
              },

              icon: const Icon(Icons.description_outlined),

              label: const Text('عرض تفاصيل الطلب'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState() {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 48),

      child: Column(
        children: [
          Icon(Icons.inbox_outlined, size: 56),

          SizedBox(height: 12),

          Text(
            'لا توجد طلبات تصحيح مطابقة حالياً',

            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,

      child: Scaffold(
        appBar: AppBar(
          title: const Text('طلبات التصحيح الواردة'),

          actions: [
            IconButton(
              onPressed: _refresh,

              icon: const Icon(Icons.refresh),

              tooltip: 'تحديث الطلبات',
            ),
          ],
        ),

        body: SafeArea(
          child: FutureBuilder<List<_CorrectionItem>>(
            future: _requests,

            builder: (context, snapshot) {
              // Loading state.
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }

              // Error state.
              if (snapshot.hasError || !snapshot.hasData) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),

                    child: Column(
                      mainAxisSize: MainAxisSize.min,

                      children: [
                        const Icon(Icons.error_outline, size: 48),

                        const SizedBox(height: 12),

                        const Text(
                          'تعذر تحميل طلبات التصحيح.\n'
                          'تحقق من الاتصال والصلاحيات.',

                          textAlign: TextAlign.center,
                        ),

                        const SizedBox(height: 16),

                        FilledButton.icon(
                          onPressed: _refresh,

                          icon: const Icon(Icons.refresh),

                          label: const Text('إعادة المحاولة'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final allRequests = snapshot.data!;

              final filteredRequests = allRequests
                  .where((item) => _filter == 'all' || item.status == _filter)
                  .toList();

              return RefreshIndicator(
                onRefresh: _refresh,

                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),

                  padding: const EdgeInsets.all(16),

                  children: [
                    Text(
                      'إجمالي الطلبات: ${allRequests.length}',

                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),

                    const SizedBox(height: 16),

                    Wrap(
                      spacing: 8,
                      runSpacing: 8,

                      children: _filters.entries.map((entry) {
                        return ChoiceChip(
                          label: Text(entry.value),

                          selected: _filter == entry.key,

                          onSelected: (_) {
                            setState(() {
                              _filter = entry.key;
                            });
                          },
                        );
                      }).toList(),
                    ),

                    const SizedBox(height: 12),

                    if (_filter != 'all')
                      Text(
                        'الطلبات المطابقة: ${filteredRequests.length}',

                        style: Theme.of(context).textTheme.bodyMedium,
                      ),

                    const SizedBox(height: 12),

                    if (filteredRequests.isEmpty)
                      _emptyState()
                    else
                      for (final item in filteredRequests) _requestCard(item),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

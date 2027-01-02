import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../models/report_categories.dart';
import '../../../app/router.dart';
import '../../../core/services/report_service.dart';
import '../../../core/config/city_runtime.dart';
import '../../../models/report_model.dart';
import '../../../models/user_role.dart';

import '../widgets/report_card.dart';
import '../logic/reports_access_loader.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String selectedStatus = 'All';
  String _search = '';
  static const _cityMode = CityRuntime.city;
  String? get selectedFirestoreStatus {
    switch (selectedStatus) {
      case 'Awaiting review':
        return 'awaiting_review';
      case 'Rejected':
        return 'rejected';
      case 'Pending':
        return 'pending';

      case 'In Progress':
        return 'in_progress';

      case 'Resolved':
        return 'resolved';

      default:
        return null;
    }
  }

  final ReportService _reportService = ReportService();
  late Future<List<ReportModel>> _reportsFuture;

  @override
  void initState() {
    super.initState();
    _reportsFuture = _loadReports();
  }

  Future<List<ReportModel>> _loadReports() async {
    final user = roleService.getCurrentUser();
    if (user == null) {
      throw StateError('User is not authenticated.');
    }

    return ReportsAccessLoader(
      getCitizenReports: _reportService.getCitizenReports,
      getEmployeeCityId: _reportService.getEmployeeCityId,
      getEmployeeReports: _reportService.getEmployeeReports,
      getLegacyMunicipalityId: _reportService.getEmployeeMunicipalityId,
      getLegacyReports: _reportService.getLegacyMunicipalityReports,
    ).load(userId: user.id, role: user.role, useCity: _cityMode);
  }

  void _refreshReports() {
    final future = _loadReports();
    setState(() {
      _reportsFuture = future;
    });
  }

  String _status(ReportModel report) {
    if (!_cityMode) return report.normalizedStatus;
    return report.effectiveDisplayStatus;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final citizen = roleService.getCurrentUserRole() == UserRole.citizen;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          citizen
              ? context.bi('بلاغاتي', 'My reports')
              : context.bi('البلاغات', 'Reports'),
        ),
        centerTitle: false,
        actions: [
          if (citizen)
            TextButton.icon(
              onPressed: () => context.go('/reports'),
              icon: const Icon(Icons.explore_outlined),
              label: Text(context.bi('استكشف', 'Explore')),
            ),
          IconButton(
            tooltip: context.bi('تحديث البلاغات', 'Refresh reports'),
            icon: const Icon(Icons.refresh),
            onPressed: _refreshReports,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 840),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: TextField(
                  onChanged: (value) => setState(() {
                    _search = value.trim().toLowerCase();
                  }),
                  decoration: InputDecoration(
                    hintText: context.bi(
                      'ابحث برقم البلاغ أو التصنيف أو الوصف',
                      'Search by report ID, category or description',
                    ),
                    prefixIcon: const Icon(Icons.search),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final status in [
                        'All',
                        if (_cityMode) 'Awaiting review',
                        'Pending',
                        'In Progress',
                        'Resolved',
                        if (_cityMode) 'Rejected',
                      ])
                        Padding(
                          padding: const EdgeInsetsDirectional.only(end: 8),
                          child: ChoiceChip(
                            label: Text(
                              context.isArabic
                                  ? localizedReportStatus(context, status)
                                  : status,
                            ),
                            selected: selectedStatus == status,
                            onSelected: (_) => setState(() {
                              selectedStatus = status;
                            }),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: FutureBuilder<List<ReportModel>>(
                  future: _reportsFuture,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState != ConnectionState.done) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (snapshot.hasError) {
                      return Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.error_outline, size: 36),
                            Text(
                              context.bi(
                                'تعذر تحميل البلاغات.',
                                'Unable to load reports.',
                              ),
                            ),
                            TextButton(
                              onPressed: _refreshReports,
                              child: Text(
                                context.bi('إعادة المحاولة', 'Try again'),
                              ),
                            ),
                          ],
                        ),
                      );
                    }
                    final all = snapshot.data ?? <ReportModel>[];
                    final filter = selectedFirestoreStatus;
                    final reports = all.where((report) {
                      final matchesStatus =
                          filter == null ||
                          _status(report).trim().toLowerCase() == filter;
                      final haystack =
                          '${report.reportId} ${ReportCategories.label(report.displayCategory)} ${context.categoryLabel(report.displayCategory)} ${report.category} ${report.officialCategory ?? ""} ${report.description}'
                              .toLowerCase();
                      return matchesStatus && haystack.contains(_search);
                    }).toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                          child: Text(
                            context.bi(
                              '${reports.length} من ${all.length} بلاغ',
                              '${reports.length} of ${all.length} reports',
                            ),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                        Expanded(
                          child: reports.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(
                                        Icons.inbox_outlined,
                                        size: 40,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        context.bi(
                                          'لا توجد بلاغات مطابقة',
                                          'No matching reports',
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () => setState(() {
                                          selectedStatus = 'All';
                                        }),
                                        child: Text(
                                          context.bi(
                                            'عرض جميع الحالات',
                                            'Show all statuses',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.builder(
                                  padding: const EdgeInsets.fromLTRB(
                                    12,
                                    4,
                                    12,
                                    24,
                                  ),
                                  itemCount: reports.length,
                                  itemBuilder: (context, index) {
                                    final report = reports[index];
                                    return ReportCard(
                                      reportId: report.reportId,
                                      category: report.displayCategory,
                                      status: _status(report),
                                      date:
                                          '${report.createdAt.day}/${report.createdAt.month}/${report.createdAt.year}',
                                      imageUrl: report.imageUrl,
                                      priority: report.priority,
                                      description: report.description,
                                      onTap: () async {
                                        await context.push(
                                          '/reports/${Uri.encodeComponent(report.reportId)}',
                                        );
                                        if (mounted) _refreshReports();
                                      },
                                    );
                                  },
                                ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

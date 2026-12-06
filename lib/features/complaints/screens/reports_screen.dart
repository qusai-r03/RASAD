import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';

import '../widgets/report_card.dart';
import '../logic/reports_access_loader.dart';

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  String selectedStatus = 'All';
  String? get selectedFirestoreStatus {
    switch (selectedStatus) {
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

  // City mode is opt-in and emulator-only until the coordinated cutover.
  static const _useEmulators = bool.fromEnvironment('USE_FIREBASE_EMULATORS');
  static const _cityRequested = bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW');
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
    ).load(
      userId: user.id,
      role: user.role,
      useCity: ReportsAccessLoader.cityPreviewEnabled(
        useEmulators: _useEmulators,
        cityRequested: _cityRequested,
      ),
    );
  }

  void _refreshReports() {
    final future = _loadReports();
    setState(() {
      _reportsFuture = future;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reports'), centerTitle: true,
        actions: [IconButton(tooltip: 'Refresh reports', icon: const Icon(Icons.refresh),
          onPressed: _refreshReports)]),
      body: Column(
        children: [
          SizedBox(
            height: 72,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(
                children: [
                  buildFilterChip('All'),
                  const SizedBox(width: 8),

                  buildFilterChip('Pending'),
                  const SizedBox(width: 8),

                  buildFilterChip('In Progress'),
                  const SizedBox(width: 8),

                  buildFilterChip('Resolved'),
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
                  return const Center(child: Text('Unable to load reports.'));
                }

                final filterStatus = selectedFirestoreStatus;

                final reports = (snapshot.data ?? <ReportModel>[]).where((
                  report,
                ) {
                  return filterStatus == null ||
                      report.status.trim().toLowerCase() == filterStatus;
                }).toList();

                if (reports.isEmpty) {
                  return const Center(
                    child: Text('No reports found for this status.'),
                  );
                }

                return ListView.builder(
                  itemCount: reports.length,
                  itemBuilder: (context, index) {
                    final report = reports[index];

                    return InkWell(
                      onTap: () async {
                        await context.push(
                          '/reports/${Uri.encodeComponent(report.reportId)}',
                        );
                        if (mounted) _refreshReports();
                      },
                      child: ReportCard(
                        reportId: report.reportId,
                        category: report.approvedStatisticsCategory ?? report.category,
                        status: report.status,
                        date:
                            '${report.createdAt.day}/${report.createdAt.month}/${report.createdAt.year}',
                        imageUrl: report.imageUrl,
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget buildFilterChip(String status) {
    return ChoiceChip(
      label: Text(status),
      selected: selectedStatus == status,
      selectedColor: Colors.blue,
      onSelected: (selected) {
        setState(() {
          selectedStatus = status;
        });
      },
    );
  }
}

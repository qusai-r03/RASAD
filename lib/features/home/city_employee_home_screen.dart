import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/config/city_runtime.dart';
import '../../core/services/city_employee_home_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/report_model.dart';
import 'widgets/area_statistics_section.dart';
import 'widgets/home_layout.dart';

class CityEmployeeHomeScreen extends StatefulWidget {
  const CityEmployeeHomeScreen({super.key, this.homeData});

  final Future<EmployeeHomeData>? homeData;

  @override
  State<CityEmployeeHomeScreen> createState() => _CityEmployeeHomeScreenState();
}

class _CityEmployeeHomeScreenState extends State<CityEmployeeHomeScreen> {
  late Future<EmployeeHomeData> _homeData;

  @override
  void initState() {
    super.initState();
    _homeData = _loadDashboard();
  }

  Future<EmployeeHomeData> _loadDashboard() {
    if (widget.homeData != null) return widget.homeData!;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final appUser = roleService.getCurrentUser();

    if (uid == null || appUser == null || appUser.id != uid) {
      return Future.error(StateError('Employee session is unavailable.'));
    }

    return EmployeeHomeService().load(uid);
  }

  Future<void> _refreshDashboard() async {
    if (!mounted) return;

    final future = _loadDashboard();

    setState(() {
      _homeData = future;
    });

    try {
      await future;
    } catch (_) {
      // FutureBuilder displays the loading error.
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: FutureBuilder<EmployeeHomeData>(
        future: _homeData,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline, size: 42, color: Colors.redAccent),
                    const SizedBox(height: 12),
                    const Text(
                      'تعذر تحميل بيانات الموظف. تحقق من تفعيل الحساب وربطه بمدينة وتوفر الصلاحيات.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _refreshDashboard,
                      icon: const Icon(Icons.refresh),
                      label: const Text('إعادة المحاولة'),
                    ),
                  ],
                ),
              ),
            );
          }
          final data = snapshot.requireData;
          return HomeLayout(
            onRefresh: _refreshDashboard,
            children: [
              HomeHeader(
                title: 'لوحة الموظف',
                subtitle: 'لوحة موظف مدينة: ${data.cityName}',
                onRefresh: _refreshDashboard,
                onProfile: () => context.go('/profile'),
              ),
              HomePanel(
                title: 'ملخص بلاغات المدينة',
                actionLabel: 'عرض الكل',
                onAction: () => context.go('/reports'),
                child: HomeStatGrid(items: [
                  HomeStat(
                    value: data.totalCount, label: 'إجمالي بلاغات المدينة',
                    icon: Icons.assignment_outlined, color: AppColors.primary,
                    background: AppColors.primarySoft,
                  ),
                  HomeStat(
                    value: data.awaitingReviewCount, label: 'بانتظار المراجعة',
                    icon: Icons.fact_check_outlined, color: const Color(0xFF6D28D9),
                    background: const Color(0xFFEDE9FE),
                  ),
                  HomeStat(
                    value: data.pendingCount, label: 'قيد الانتظار',
                    icon: Icons.description_outlined, color: AppColors.newFg,
                    background: AppColors.newBg,
                  ),
                  HomeStat(
                    value: data.inProgressCount, label: 'قيد المعالجة',
                    icon: Icons.schedule, color: const Color(0xFF8A5800),
                    background: AppColors.progressBg,
                  ),
                  HomeStat(
                    value: data.resolvedCount, label: 'تم الحل',
                    icon: Icons.check_circle_outline, color: const Color(0xFF166534),
                    background: AppColors.doneBg,
                  ),
                  HomeStat(
                    value: data.rejectedCount, label: 'مرفوض',
                    icon: Icons.cancel_outlined, color: const Color(0xFF475569),
                    background: const Color(0xFFF0F2F5),
                  ),
                ]),
              ),
              HomePanel(
                title: 'إدارة البلاغات',
                child: CityRuntime.corrections
                    ? HomeColumns(first: _mapAction(), second: _correctionsAction())
                    : _mapAction(),
              ),
              HomeColumns(
                first: HomePanel(
                  title: 'أحدث البلاغات',
                  child: data.latestReports.isEmpty
                      ? const Text('لا توجد بلاغات لهذه المدينة حالياً')
                      : Column(
                          children: [
                            for (final report in data.latestReports) ...[
                              HomeReportRow(
                                report: report,
                                status: _dashboardStatus(report),
                                onTap: () => context.push('/reports/${Uri.encodeComponent(report.reportId)}'),
                              ),
                              if (report != data.latestReports.last) const SizedBox(height: 8),
                            ],
                          ],
                        ),
                ),
                second: Material(
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: const BorderSide(color: AppColors.border),
                  ),
                  child: Theme(
                    data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      key: const PageStorageKey('employee-area-statistics'),
                      title: const Text('إحصائيات المناطق', style: TextStyle(
                        fontWeight: FontWeight.w800, fontSize: 17,
                      )),
                      subtitle: Text('${data.areaStatistics.length} مناطق'),
                      leading: const Icon(Icons.analytics_outlined, color: AppColors.primary),
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      children: [AreaStatisticsSection.fromHomeData(data)],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  String _dashboardStatus(ReportModel report) {
    final review = ReportModel.statusKey(report.reviewStatus);
    if (review.isEmpty || review == 'pending' || review == 'awaitingreview') {
      return 'awaiting_review';
    }
    if (review == 'rejected') return 'rejected';
    if (review != 'approved') return 'unknown';
    return switch (ReportModel.statusKey(report.status)) {
      'pending' => 'pending',
      'inprogress' => 'in_progress',
      'resolved' => 'resolved',
      _ => 'unknown',
    };
  }

  Widget _mapAction() => HomeAction(
    title: 'عرض الخريطة',
    icon: Icons.map_outlined,
    onTap: () => context.go('/map'),
  );

  Widget _correctionsAction() => HomeAction(
    title: 'طلبات التصحيح الواردة',
    icon: Icons.rate_review_outlined,
    onTap: () async {
      await context.push('/employee/correction-requests');
      if (mounted) await _refreshDashboard();
    },
  );
}

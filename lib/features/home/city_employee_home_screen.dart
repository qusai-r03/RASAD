import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../models/report_categories.dart';
import '../../app/router.dart';
import '../../core/config/city_runtime.dart';
import '../../core/services/city_employee_home_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/report_model.dart';
import 'widgets/area_statistics_section.dart';

class CityEmployeeHomeScreen extends StatefulWidget {
  const CityEmployeeHomeScreen({super.key});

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

  void _comingSoon() {
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('الخريطة ستتوفر قريباً')));
  }

  String _normalizeStatus(String? status) {
    return (status ?? '').trim().toLowerCase().replaceAll(
      RegExp(r'[\s_-]+'),
      '',
    );
  }

  String _reportStatusLabel(ReportModel report) {
    final reviewStatus = _normalizeStatus(report.reviewStatus);

    if (reviewStatus.isEmpty ||
        reviewStatus == 'pending' ||
        reviewStatus == 'awaitingreview') {
      return 'بانتظار المراجعة';
    }

    if (reviewStatus == 'rejected') {
      return 'مرفوض';
    }

    if (reviewStatus == 'approved') {
      switch (_normalizeStatus(report.status)) {
        case 'pending':
          return 'قيد الانتظار';
        case 'inprogress':
          return 'قيد المعالجة';
        case 'resolved':
          return 'تم الحل';
        default:
          return 'حالة غير معروفة';
      }
    }

    return 'حالة غير معروفة';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: FutureBuilder<EmployeeHomeData>(
          future: _homeData,
          builder: (context, snapshot) {
            // Loading State
            if (snapshot.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }

            // Error State and Retry
            if (snapshot.hasError || !snapshot.hasData) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.error_outline,
                        size: 42,
                        color: Colors.redAccent,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'تعذر تحميل بيانات الموظف.\n'
                        'تأكد من تفعيل الحساب وربطه بمدينة '
                        'وتوفر صلاحية الوصول إلى البلاغات.',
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

            final data = snapshot.data!;

            return Directionality(
              textDirection: TextDirection.rtl,
              child: RefreshIndicator(
                onRefresh: _refreshDashboard,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(16),
                  children: [
                    // Employee Header
                    Row(
                      children: [
                        const CircleAvatar(
                          radius: 22,
                          backgroundColor: Color(0xFFE3EEF3),
                          child: Icon(Icons.person, color: Color(0xFF1E4D5C)),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: _refreshDashboard,
                          icon: const Icon(Icons.refresh),
                          tooltip: 'تحديث البيانات',
                        ),
                        IconButton(
                          onPressed: () => context.go('/profile'),
                          icon: const Icon(Icons.account_circle_outlined),
                          tooltip: 'الملف الشخصي',
                        ),
                      ],
                    ),

                    const SizedBox(height: 12),

                    const Text(
                      'مرحباً بك في رصد!',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      'لوحة موظف مدينة: ${data.cityName}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 14,
                      ),
                    ),

                    const SizedBox(height: 22),

                    // Total City Reports
                    _statCard(
                      value: data.totalCount,
                      label: 'إجمالي بلاغات المدينة',
                      icon: Icons.assignment_outlined,
                      background: AppColors.primarySoft,
                      foreground: AppColors.primary,
                    ),

                    const SizedBox(height: 10),

                    // Awaiting Review Counter
                    _statCard(
                      value: data.awaitingReviewCount,
                      label: 'بانتظار المراجعة',
                      icon: Icons.fact_check_outlined,
                      background: const Color(0xFFEDE9FE),
                      foreground: const Color(0xFF6D28D9),
                    ),

                    const SizedBox(height: 10),

                    // Approved Complaint Status Counters
                    Row(
                      children: [
                        Expanded(
                          child: _statCard(
                            value: data.pendingCount,
                            label: 'قيد الانتظار',
                            icon: Icons.description_outlined,
                            background: AppColors.newBg,
                            foreground: AppColors.newFg,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _statCard(
                            value: data.inProgressCount,
                            label: 'قيد المعالجة',
                            icon: Icons.schedule,
                            background: AppColors.progressBg,
                            foreground: AppColors.progressFg,
                          ),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    _statCard(
                      value: data.resolvedCount,
                      label: 'تم الحل',
                      icon: Icons.check_circle_outline,
                      background: AppColors.doneBg,
                      foreground: AppColors.doneFg,
                    ),

                    const SizedBox(height: 20),

                    // Map Button
                    FilledButton.icon(
                      onPressed: _comingSoon,
                      icon: const Icon(Icons.map_outlined),
                      label: const Text('عرض الخريطة'),
                    ),

                    if (CityRuntime.corrections) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: () async {
                          await context.push('/employee/correction-requests');

                          if (mounted) {
                            await _refreshDashboard();
                          }
                        },
                        icon: const Icon(Icons.rate_review_outlined),
                        label: const Text('طلبات التصحيح الواردة'),
                      ),
                    ],
                    // Area Statistics
                    const SizedBox(height: 24),

                    AreaStatisticsSection.fromHomeData(data),

                    // Recent Reports
                    const SizedBox(height: 24),

                    Row(
                      children: [
                        const Text(
                          'أحدث البلاغات',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: () => context.go('/reports'),
                          child: const Text('عرض الكل'),
                        ),
                      ],
                    ),

                    const SizedBox(height: 10),

                    // Empty State
                    if (data.latestReports.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: AppColors.primarySoft,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: const Center(
                          child: Text(
                            'لا توجد بلاغات لهذه المدينة حالياً',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      )
                    else
                      for (final report in data.latestReports)
                        _reportCard(report),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // Report Status Counter Card
  Widget _statCard({
    required int value,
    required String label,
    required IconData icon,
    required Color background,
    required Color foreground,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 8),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Icon(icon, color: foreground, size: 26),
          const SizedBox(height: 8),
          Text(
            '$value',
            style: TextStyle(
              fontSize: 25,
              fontWeight: FontWeight.w800,
              color: foreground,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: foreground,
            ),
          ),
        ],
      ),
    );
  }

  // Recent Report Card
  Widget _reportCard(ReportModel report) {
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: Icon(
          ReportCategories.icon(report.displayCategory),
          color: AppColors.primary,
        ),
        title: Text(
          ReportCategories.label(report.displayCategory),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          report.description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          _reportStatusLabel(report),
          style: const TextStyle(color: AppColors.muted, fontSize: 12),
        ),
        onTap: () =>
            context.push('/reports/${Uri.encodeComponent(report.reportId)}'),
      ),
    );
  }
}

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../core/l10n/ui_language.dart';

import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/config/city_runtime.dart';
import 'city_employee_home_screen.dart';
import '../../core/services/employee_home_service.dart';
import '../../core/theme/app_theme.dart';
import 'widgets/home_layout.dart';

class EmployeeHomeScreen extends StatefulWidget {
  const EmployeeHomeScreen({super.key});

  @override
  State<EmployeeHomeScreen> createState() => _EmployeeHomeScreenState();
}

class _EmployeeHomeScreenState extends State<EmployeeHomeScreen> {
  late final Future<EmployeeHomeData> _homeData;
  static const _cityPreview = CityRuntime.city;

  @override
  void initState() {
    super.initState();

    if (_cityPreview) return;
    final uid = FirebaseAuth.instance.currentUser?.uid;
    final appUser = roleService.getCurrentUser();

    if (uid == null || appUser == null || appUser.id != uid) {
      _homeData = Future.error(StateError('Employee session is unavailable.'));
    } else {
      _homeData = EmployeeHomeService().load(uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cityPreview) return const CityEmployeeHomeScreen();
    return Scaffold(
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
                  child: Text(
                    context.bi(
                      'تعذر تحميل بيانات الموظف.\nتأكد من وجود حساب الموظف وبلديته في Firestore.',
                      'Unable to load employee data. Check account and municipality configuration.',
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final data = snapshot.data!;

            return HomeLayout(
              children: [
                HomeHeader(
                  title: context.bi('لوحة الموظف', 'Employee dashboard'),
                  subtitle: context.bi(
                    'لوحة موظف البلدية: ${context.cityLabel(data.municipalityId)}',
                    'Municipality dashboard: ${context.cityLabel(data.municipalityId)}',
                  ),
                  onProfile: () => context.go('/profile'),
                ),
                HomePanel(
                  title: context.bi('ملخص البلاغات', 'Reports summary'),
                  actionLabel: context.bi('عرض الكل', 'View all'),
                  onAction: () => context.go('/reports'),
                  child: HomeStatGrid(
                    items: [
                      HomeStat(
                        value: data.pendingCount,
                        label: context.bi('بلاغات جديدة', 'New reports'),
                        icon: Icons.description_outlined,
                        color: AppColors.newFg,
                        background: AppColors.newBg,
                      ),
                      HomeStat(
                        value: data.inProgressCount,
                        label: context.bi('قيد الإصلاح', 'In progress'),
                        icon: Icons.schedule,
                        color: const Color(0xFF8A5800),
                        background: AppColors.progressBg,
                      ),
                      HomeStat(
                        value: data.resolvedCount,
                        label: context.bi('مكتملة', 'Completed'),
                        icon: Icons.check_circle_outline,
                        color: const Color(0xFF166534),
                        background: AppColors.doneBg,
                      ),
                    ],
                  ),
                ),
                HomeColumns(
                  first: HomePanel(
                    title: context.bi('أحدث البلاغات', 'Latest reports'),
                    child: data.latestReports.isEmpty
                        ? Text(
                            context.bi(
                              'لا توجد بلاغات لهذه البلدية حالياً',
                              'No reports for this municipality',
                            ),
                          )
                        : Column(
                            children: [
                              for (final report in data.latestReports) ...[
                                HomeReportRow(
                                  report: report,
                                  status: report.normalizedStatus,
                                  onTap: () => context.go('/reports'),
                                ),
                                if (report != data.latestReports.last)
                                  const SizedBox(height: 8),
                              ],
                            ],
                          ),
                  ),
                  second: HomePanel(
                    title: context.bi('إدارة البلاغات', 'Manage reports'),
                    child: HomeAction(
                      title: context.bi('عرض الخريطة', 'View map'),
                      icon: Icons.map_outlined,
                      onTap: () => context.go('/map'),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

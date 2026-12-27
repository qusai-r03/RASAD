import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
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
                    'تعذر تحميل بيانات الموظف.\n'
                    'تأكد من وجود حساب الموظف وبلديته في Firestore.',
                    textAlign: TextAlign.center,
                  ),
                ),
              );
            }

            final data = snapshot.data!;

            return HomeLayout(
              children: [
                HomeHeader(
                  title: 'لوحة الموظف',
                  subtitle: 'لوحة موظف البلدية: ${data.municipalityId}',
                  onProfile: () => context.go('/profile'),
                ),
                HomePanel(
                  title: 'ملخص البلاغات',
                  actionLabel: 'عرض الكل',
                  onAction: () => context.go('/reports'),
                  child: HomeStatGrid(items: [
                    HomeStat(
                      value: data.pendingCount, label: 'بلاغات جديدة',
                      icon: Icons.description_outlined, color: AppColors.newFg,
                      background: AppColors.newBg,
                    ),
                    HomeStat(
                      value: data.inProgressCount, label: 'قيد المعالجة',
                      icon: Icons.schedule, color: const Color(0xFF8A5800),
                      background: AppColors.progressBg,
                    ),
                    HomeStat(
                      value: data.resolvedCount, label: 'مكتملة',
                      icon: Icons.check_circle_outline, color: const Color(0xFF166534),
                      background: AppColors.doneBg,
                    ),
                  ]),
                ),
                HomeColumns(
                  first: HomePanel(
                    title: 'أحدث البلاغات',
                    child: data.latestReports.isEmpty
                        ? const Text('لا توجد بلاغات لهذه البلدية حالياً')
                        : Column(
                            children: [
                              for (final report in data.latestReports) ...[
                                HomeReportRow(
                                  report: report,
                                  status: report.normalizedStatus,
                                  onTap: () => context.go('/reports'),
                                ),
                                if (report != data.latestReports.last) const SizedBox(height: 8),
                              ],
                            ],
                          ),
                  ),
                  second: HomePanel(
                    title: 'إدارة البلاغات',
                    child: HomeAction(
                      title: 'عرض الخريطة',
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

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../map/route_check.dart';
import '../../app/router.dart';
import '../../core/services/report_submission_service.dart';
import '../../core/services/local_report_submission_service.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/citizen_home_service.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/widgets/rasd_logo.dart';
import '../../shared/widgets/widgets.dart';
import 'widgets/home_layout.dart';

class CitizenHomeScreen extends StatefulWidget {
  const CitizenHomeScreen({super.key, this.homeData});

  final Future<CitizenHomeData>? homeData;

  @override
  State<CitizenHomeScreen> createState() => _CitizenHomeScreenState();
}

class _CitizenHomeScreenState extends State<CitizenHomeScreen> {
  late final Future<CitizenHomeData> _homeData;

  @override
  void initState() {
    super.initState();
    final homeData = widget.homeData;
    if (homeData != null) {
      _homeData = homeData;
      return;
    }
    final uid = roleService.getCurrentUser()?.id;
    _homeData = uid == null
        ? Future.error(StateError('Citizen not authenticated'))
        : CitizenHomeService().load(uid);
  }

  void _comingSoon() => showSoon(context);

  void _submitReport() {
    if (realSubmissionEnabled) {
      context.push('/add-report');
    } else if (localSubmissionEnabled) {
      context.push('/submit-report');
    } else {
      _comingSoon();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: FutureBuilder<CitizenHomeData>(
        future: _homeData,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError || !snapshot.hasData) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text('تعذر تحميل البلاغات. تحقق من الاتصال وحاول مجدداً.',
                    textAlign: TextAlign.center),
              ),
            );
          }
          final data = snapshot.requireData;
          final report = data.latestReport;
          return HomeLayout(
            children: [
              HomeHeader(
                title: 'مرحباً بك في رصد!',
                subtitle: context.tr('citizenTagline'),
                leading: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 82),
                  child: const RasdLogo(size: 34),
                ),
                onProfile: () => context.go('/profile'),
              ),
              HomeColumns(
                first: _reportHero(),
                second: HomePanel(
                  title: context.tr('mySummary'),
                  actionLabel: context.tr('viewAllMine'),
                  onAction: () => context.go('/reports'),
                  child: HomeStatGrid(items: [
                    HomeStat(
                      value: data.pendingCount, label: context.tr('statusWaiting'),
                      icon: Icons.schedule, color: AppColors.newFg, background: AppColors.newBg,
                      onTap: () => context.go('/reports'),
                    ),
                    HomeStat(
                      value: data.inProgressCount, label: context.tr('statusProgress'),
                      icon: Icons.timelapse, color: const Color(0xFF8A5800),
                      background: AppColors.progressBg, onTap: () => context.go('/reports'),
                    ),
                    HomeStat(
                      value: data.resolvedCount, label: context.tr('statusDone'),
                      icon: Icons.check_circle_outline, color: const Color(0xFF166534),
                      background: AppColors.doneBg, onTap: () => context.go('/reports'),
                    ),
                  ]),
                ),
              ),
              HomeColumns(
                first: HomePanel(
                  title: 'الخريطة والطريق',
                  child: Column(
                    children: [
                      HomeAction(
                        title: context.tr('viewOnMap'),
                        subtitle: 'استعرض البلاغات المعتمدة على الخريطة.',
                        icon: Icons.map_outlined,
                        onTap: () => context.go('/map'),
                      ),
                      const SizedBox(height: 8),
                      HomeAction(
                        title: context.tr('checkRoute'),
                        subtitle: routeCheckEnabled ? context.tr('routeTitle') : context.tr('soon'),
                        icon: Icons.route_outlined,
                        onTap: routeCheckEnabled
                            ? () => context.push('/route-check')
                            : _comingSoon,
                      ),
                      const SizedBox(height: 12),
                      const Text(
                        'تنبيهات الأماكن المحفوظة غير متاحة حالياً.',
                        style: TextStyle(color: AppColors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                second: HomePanel(
                  title: context.tr('latestUpdate'),
                  child: report == null
                      ? const Text('لم تقدّم أي بلاغات بعد.')
                      : HomeReportRow(
                          report: report,
                          onTap: () => context.push('/reports/${Uri.encodeComponent(report.reportId)}'),
                        ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _reportHero() => Material(
    color: AppColors.primary,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: _submitReport,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(Icons.add_a_photo_outlined, color: Colors.white, size: 30),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(context.tr('heroTitle'), style: const TextStyle(
                    color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800,
                  )),
                  const SizedBox(height: 6),
                  Text(context.tr('heroSub'), style: const TextStyle(color: Color(0xFFE2EDF6))),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(9)),
                    child: const Text('تقديم بلاغ جديد', style: TextStyle(
                      color: AppColors.primary, fontWeight: FontWeight.w800,
                    )),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

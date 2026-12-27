import '../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'citizen_bottom_bar.dart';
import '../../core/services/local_report_submission_service.dart';
import '../../core/services/report_submission_service.dart';

class CitizenShell extends StatelessWidget {
  final Widget child;

  const CitizenShell({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final path = GoRouterState.of(context).uri.path;

    final selectedIndex = switch (path) {
      '/map' => 1,
      '/reports' => 2,
      '/profile' => 3,
      _ => 0,
    };

    return Scaffold(
      body: child,
      bottomNavigationBar: CitizenBottomBar(
        selectedIndex: selectedIndex,
        onHome: () => context.go('/dashboard'),
        onReports: () => context.go('/reports'),
        onMap: () => context.go('/map'),
        onAdd: () {
          if (realSubmissionEnabled) {
            context.push('/add-report');
          } else if (localSubmissionEnabled) {
            context.push('/submit-report');
          } else {
            _comingSoon(context);
          }
        },
        onProfile: () => context.go('/profile'),
      ),
    );
  }

  void _comingSoon(BuildContext context) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.bi(
            'هذه الميزة ستتوفر قريباً',
            'This feature will be available soon',
          ),
        ),
      ),
    );
  }
}

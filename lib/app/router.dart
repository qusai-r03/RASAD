import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/complaints/screens/report_details_screen.dart';
import '../features/complaints/screens/local_report_submission_screen.dart';
import '../features/complaints/screens/add_report_screen.dart';
import '../core/services/report_submission_service.dart';
import '../core/services/local_report_submission_service.dart';
import '../shared/widgets/employee_shell.dart';
import '../features/profile/profile_screen.dart';
import '../features/map/map_screen.dart';
import '../features/complaints/screens/reports_screen.dart';
import '../shared/widgets/citizen_shell.dart';
import '../models/user_role.dart';
import '../features/authentication/screens/login_screen.dart';
import '../core/constants/role_permissions.dart';
import '../core/routing/role_guard.dart';
import '../core/routing/role_dashboard.dart';
import '../core/services/role_service.dart';

final RoleService roleService = RoleService();

final GoRouter appRouter = GoRouter(
  initialLocation: '/',

  refreshListenable: roleService,

  redirect: (context, state) {
    final role = roleService.getCurrentUserRole();
    final path = state.uri.path;
    // Wait until Firebase session restoration finishes.
    if (roleService.isRestoringSession) {
      return path == '/loading' ? null : '/loading';
    }

    // Leave loading screen after session restoration.
    if (path == '/loading') {
      return role == null ? '/login' : '/dashboard';
    }

    // Open login if the user is not authenticated.
    if (path == '/') {
      return role == null ? '/login' : '/dashboard';
    }

    // Already signed-in users go to their dashboard.
    if (path == '/login' && role != null) {
      return '/dashboard';
    }

    // Protect the dashboard.
    // Protect authenticated application pages.
    if ((path == '/dashboard' ||
            path == '/reports' ||
            path.startsWith('/reports/') ||
            path == '/profile') &&
        role == null) {
      return '/login';
    }
    if (path == '/map') {
      if (role == null) return '/login';
      if (role != UserRole.citizen) return '/dashboard';
    }
    if (path == '/submit-report') {
      if (role == null) return '/login';
      if (role != UserRole.citizen || !localSubmissionEnabled) return '/dashboard';
    }
    if (path == '/add-report') {
      if (role == null) return '/login';
      if (role != UserRole.citizen || !realSubmissionEnabled) return '/dashboard';
    }
    // Protect employee-only routes.
    if (path.startsWith('/employee/') && role == null) {
      return '/login';
    }

    return null;
  },

  routes: [
    GoRoute(
      path: '/loading',
      builder: (context, state) {
        return const Scaffold(body: Center(child: CircularProgressIndicator()));
      },
    ),
    GoRoute(
      path: '/',
      builder: (context, state) {
        return const Scaffold(body: Center(child: Text('Welcome to RASD')));
      },
    ),

    // Ghazal's original login screen.
    GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
    ShellRoute(
      builder: (context, state, child) {
        final role = roleService.getCurrentUserRole();

        if (role == UserRole.citizen) {
          return CitizenShell(child: child);
        }

        if (role == UserRole.employee) {
          return EmployeeShell(child: child);
        }

        return child;
      },
      routes: [
        GoRoute(
          path: '/map',
          builder: (context, state) {
            final citizenId = roleService.getCurrentUser()?.id;
            if (citizenId == null) {
              return const Scaffold(
                body: Center(child: Text('Not authenticated')),
              );
            }
            return MapScreen(
              key: ValueKey(citizenId),
              citizenId: citizenId,
            );
          },
        ),
        // Citizen or employee dashboard based on role.
        GoRoute(
          path: '/dashboard',
          builder: (context, state) {
            final role = roleService.getCurrentUserRole();

            if (role == null) {
              return const Scaffold(
                body: Center(child: Text('Not authenticated')),
              );
            }

            final permission = role == UserRole.citizen
                ? AppPermission.viewCitizenHome
                : AppPermission.viewEmployeeHome;

            return RoleGuard(
              roleService: roleService,
              requiredPermission: permission,
              child: RoleDashboard(role: role),
            );
          },
        ),
        GoRoute(
          path: '/reports',
          builder: (context, state) {
            final role = roleService.getCurrentUserRole();

            if (role == null) {
              return const Scaffold(
                body: Center(child: Text('Not authenticated')),
              );
            }

            final permission = role == UserRole.citizen
                ? AppPermission.viewOwnReports
                : AppPermission.viewMunicipalityReports;

            return RoleGuard(
              roleService: roleService,
              requiredPermission: permission,
              child: const ReportsScreen(),
            );
          },
        ),
        GoRoute(
          path: '/reports/:reportId',
          builder: (context, state) {
            final role = roleService.getCurrentUserRole();

            if (role == null) {
              return const Scaffold(
                body: Center(child: Text('Not authenticated')),
              );
            }

            final permission = role == UserRole.citizen
                ? AppPermission.viewOwnReports
                : AppPermission.viewMunicipalityReports;

            final reportId = state.pathParameters['reportId']!;

            return RoleGuard(
              roleService: roleService,
              requiredPermission: permission,
              child: ReportDetailsScreen(reportId: reportId),
            );
          },
        ),
        GoRoute(
          path: '/profile',
          builder: (context, state) {
            final role = roleService.getCurrentUserRole();

            if (role == null) {
              return const Scaffold(
                body: Center(child: Text('Not authenticated')),
              );
            }

            final permission = role == UserRole.citizen
                ? AppPermission.viewCitizenHome
                : AppPermission.viewEmployeeHome;

            return RoleGuard(
              roleService: roleService,
              requiredPermission: permission,
              child: const ProfileScreen(),
            );
          },
        ),
      ],
    ),

    GoRoute(
      path: '/submit-report',
      builder: (context, state) => const LocalReportSubmissionScreen(),
    ),
    GoRoute(
      path: '/add-report',
      builder: (context, state) => const AddReportScreen(),
    ),
    // Employee reports.
    GoRoute(
      path: '/employee/reports',
      builder: (context, state) {
        return RoleGuard(
          roleService: roleService,
          requiredPermission: AppPermission.viewMunicipalityReports,
          child: const Scaffold(
            body: Center(child: Text('Employee Reports - Access Granted')),
          ),
        );
      },
    ),
  ],
);

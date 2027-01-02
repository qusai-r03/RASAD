import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../features/complaints/screens/report_details_screen.dart';
import '../features/complaints/screens/local_report_submission_screen.dart';
import '../features/complaints/screens/add_report_screen.dart';
import '../features/complaints/screens/employee_correction_requests_screen.dart';

import '../core/config/city_runtime.dart';
import '../core/services/report_submission_service.dart';
import '../core/services/local_report_submission_service.dart';
import '../shared/widgets/employee_shell.dart';
import '../features/alerts/citizen_alerts.dart';
import '../features/profile/profile_screen.dart';
import '../features/map/map_screen.dart';
import '../features/map/shared_map.dart';
import '../features/map/route_check.dart';
import '../features/map/explore_reports.dart';
import '../features/map/route_check_screen.dart';
import '../features/complaints/screens/reports_screen.dart';
import '../shared/widgets/citizen_shell.dart';
import '../models/user_role.dart';
import '../core/l10n/ui_language.dart';
import '../features/home/widgets/week78_feature_pages.dart';
import '../features/notifications/screens/notification_settings_screen.dart';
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

    // Protect authenticated application pages.
    if ((path == '/dashboard' ||
            path == '/reports' ||
            path.startsWith('/reports/') ||
            path == '/profile') &&
        role == null) {
      return '/login';
    }

    // Shared map.
    if (path == '/map') {
      if (role == null) return '/login';
      if (role != UserRole.citizen && role != UserRole.employee) {
        return '/dashboard';
      }
    }

    // Week 7-8 citizen-only feature pages.
    if (path == '/saved-places' ||
        path == '/notifications' ||
        path == '/notification-settings') {
      if (role == null) return '/login';
      if (role != UserRole.citizen) return '/dashboard';
    }

    // Experimental route check shortcut for citizens.
    if (path == '/route-check') {
      if (role == null) return '/login';
      if (role != UserRole.citizen || !routeCheckEnabled) return '/dashboard';
    }

    // Local report submission.
    if (path == '/submit-report') {
      if (role == null) return '/login';

      if (role != UserRole.citizen || !localSubmissionEnabled) {
        return '/dashboard';
      }
    }

    // Real report submission.
    if (path == '/add-report') {
      if (role == null) return '/login';

      if (role != UserRole.citizen || !realSubmissionEnabled) {
        return '/dashboard';
      }
    }

    // Protect employee-only routes.
    if (path.startsWith('/employee/')) {
      if (role == null) return '/login';

      if (role != UserRole.employee) {
        return '/dashboard';
      }
    }

    // Week 4: Protect correction requests when disabled.
    if (path == '/employee/correction-requests' && !CityRuntime.corrections) {
      return '/dashboard';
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

    GoRoute(
      path: '/route-check',
      builder: (context, state) {
        final viewerId = roleService.getCurrentUser()?.id;
        if (viewerId == null) {
          return const Scaffold(body: Center(child: Text('Not authenticated')));
        }
        return RouteCheckScreen(
          center: const LatLng(31.3, 36.4),
          locateOnOpen: true,
          viewerId: viewerId,
        );
      },
    ),

    GoRoute(
      path: '/notification-settings',
      builder: (context, state) {
        final uid = roleService.getCurrentUser()?.id;

        if (uid == null) {
          return const Scaffold();
        }

        return NotificationSettingsScreen(
          key: ValueKey(uid),
          citizenId: uid,
          api: CitizenAlerts.forUser(roleService, uid),
        );
      },
    ),

    GoRoute(
      path: '/saved-places',
      builder: (context, state) {
        final uid = roleService.getCurrentUser()?.id;

        if (uid == null) {
          return const Scaffold();
        }

        return Week78SavedPlacesPage(
          key: ValueKey(uid),
          isArabic: context.isArabic,
        );
      },
    ),

    GoRoute(
      path: '/notifications',
      builder: (context, state) {
        final uid = roleService.getCurrentUser()?.id;

        if (uid == null) {
          return const Scaffold();
        }

        return Week78NotificationsPage(
          citizenId: uid,
          isArabic: context.isArabic,
        );
      },
    ),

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
        // Shared map.
        GoRoute(
          path: '/map',
          builder: (context, state) {
            final viewerId = roleService.getCurrentUser()?.id;

            if (viewerId == null) {
              return const Scaffold(
                body: Center(child: Text('Not authenticated')),
              );
            }

            final targetReportId = mapTargetReportId(state.uri);
            return MapScreen(
              key: ValueKey((viewerId, targetReportId)),
              viewerId: viewerId,
              targetReportId: targetReportId,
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

        // Shared reports screen.
        GoRoute(
          path: '/reports',
          builder: (context, state) {
            final viewer = roleService.getCurrentUser();
            final role = viewer?.role;

            if (viewer == null || role == null) {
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
              child:
                  role == UserRole.citizen &&
                      state.uri.queryParameters['view'] != 'mine'
                  ? ExploreReports(
                      viewerId: viewer.id,
                      key: ValueKey(viewer.id),
                    )
                  : const ReportsScreen(),
            );
          },
        ),

        // Shared report details.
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

        // Shared profile.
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

    // Local report submission.
    GoRoute(
      path: '/submit-report',
      builder: (context, state) => const LocalReportSubmissionScreen(),
    ),

    // Real report submission.
    GoRoute(
      path: '/add-report',
      builder: (context, state) => const AddReportScreen(),
    ),

    // Week 4 - Member 1:
    // Employee Correction Requests.
    GoRoute(
      path: '/employee/correction-requests',

      redirect: (context, state) {
        final role = roleService.getCurrentUserRole();

        if (role == null) {
          return '/login';
        }

        if (role != UserRole.employee || !CityRuntime.corrections) {
          return '/dashboard';
        }

        return null;
      },

      builder: (context, state) {
        final uid = roleService.getCurrentUser()?.id;

        if (uid == null) {
          return const Scaffold(
            body: Center(child: Text('تعذر التحقق من حساب الموظف')),
          );
        }

        return RoleGuard(
          roleService: roleService,
          requiredPermission: AppPermission.viewMunicipalityReports,
          child: EmployeeCorrectionRequestsScreen(
            key: ValueKey(uid),
            employeeUid: uid,
          ),
        );
      },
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

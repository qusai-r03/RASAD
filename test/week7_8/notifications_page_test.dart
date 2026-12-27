import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'package:city_issue_reporter/app/router.dart';
import 'package:city_issue_reporter/models/app_user.dart';
import 'package:city_issue_reporter/models/user_role.dart';
import 'package:city_issue_reporter/features/map/shared_map.dart';
import 'package:city_issue_reporter/features/notifications/screens/notifications_page.dart';
import 'package:city_issue_reporter/features/notifications/screens/notifications_screen.dart';

class FakeNotificationsRepository implements NotificationsRepository {
  List<RasdNotificationViewData> items = [];
  final List<String> markedIds = [];

  int loadCalls = 0;
  bool failLoad = false;
  bool failMark = false;

  Completer<List<RasdNotificationViewData>>? pendingLoad;

  @override
  Future<List<RasdNotificationViewData>> load() async {
    loadCalls++;

    if (failLoad) {
      throw StateError('Load failed');
    }

    if (pendingLoad != null) {
      return pendingLoad!.future;
    }

    return List.of(items);
  }

  @override
  Future<void> markAsRead(String notificationId) async {
    if (failMark) {
      throw StateError('Mark failed');
    }

    markedIds.add(notificationId);

    items = items.map((item) {
      if (item.id != notificationId) return item;

      return RasdNotificationViewData(
        id: item.id,
        reportId: item.reportId,
        title: item.title,
        message: item.message,
        createdAt: item.createdAt,
        isRead: true,
        type: item.type,
      );
    }).toList();
  }
}

RasdNotificationViewData notification({
  String id = 'n1',
  String reportId = '',
  bool isRead = false,
  RasdNotificationType type = RasdNotificationType.reportStatus,
}) {
  return RasdNotificationViewData(
    id: id,
    reportId: reportId,
    title: 'Notification $id',
    message: 'Message $id',
    createdAt: null,
    isRead: isRead,
    type: type,
  );
}

void main() {
  late FakeNotificationsRepository repository;

  setUp(() {
    repository = FakeNotificationsRepository();

    roleService.completeSessionRestore(
      AppUser(id: 'citizen-1', role: UserRole.citizen),
    );
  });

  tearDown(() {
    roleService.clearMockUser();
  });

  Future<void> openPage(WidgetTester tester, {bool isArabic = false}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          repository: repository,
          citizenId: 'citizen-1',
          isArabic: isArabic,
        ),
      ),
    );

    await tester.pumpAndSettle();
  }

  NotificationsScreen screen(WidgetTester tester) {
    return tester.widget<NotificationsScreen>(find.byType(NotificationsScreen));
  }

  testWidgets('Shows empty notifications state', (tester) async {
    await openPage(tester);

    expect(find.text('No notifications yet'), findsOneWidget);
    expect(repository.loadCalls, 1);
  });

  testWidgets('Displays notifications and unread count', (tester) async {
    repository.items = [
      notification(id: 'n1'),
      notification(id: 'n2', isRead: true),
    ];

    await openPage(tester);

    expect(find.text('Notification n1'), findsOneWidget);
    expect(find.text('Notification n2'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('Unread filter hides read notifications', (tester) async {
    repository.items = [
      notification(id: 'n1'),
      notification(id: 'n2', isRead: true),
    ];

    await openPage(tester);

    await tester.tap(find.text('Unread'));
    await tester.pumpAndSettle();

    expect(find.text('Notification n1'), findsOneWidget);
    expect(find.text('Notification n2'), findsNothing);

    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();

    expect(find.text('Notification n2'), findsOneWidget);
  });

  testWidgets('Displays Arabic interface', (tester) async {
    await openPage(tester, isArabic: true);

    expect(screen(tester).isArabic, isTrue);

    final directionality = tester.widget<Directionality>(
      find
          .descendant(
            of: find.byType(NotificationsScreen),
            matching: find.byType(Directionality),
          )
          .first,
    );

    expect(directionality.textDirection, TextDirection.rtl);
  });

  testWidgets('Shows loading indicator', (tester) async {
    final completer = Completer<List<RasdNotificationViewData>>();
    repository.pendingLoad = completer;

    await tester.pumpWidget(
      MaterialApp(
        home: NotificationsPage(
          repository: repository,
          citizenId: 'citizen-1',
          isArabic: false,
        ),
      ),
    );

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    completer.complete([]);
    await tester.pumpAndSettle();

    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('Load error can be retried', (tester) async {
    repository.failLoad = true;

    await openPage(tester);

    expect(find.text('Unable to load notifications'), findsOneWidget);

    repository.failLoad = false;

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(find.text('No notifications yet'), findsOneWidget);
    expect(repository.loadCalls, 2);
  });

  testWidgets('Opening unread notification marks it as read', (tester) async {
    repository.items = [notification()];

    await openPage(tester);

    await tester.tap(find.byKey(const ValueKey('notification-n1')));
    await tester.pumpAndSettle();

    expect(repository.markedIds, ['n1']);
    expect(screen(tester).notifications.single.isRead, isTrue);
  });

  testWidgets('Opening read notification does not mark it again', (
    tester,
  ) async {
    repository.items = [notification(isRead: true)];

    await openPage(tester);

    await tester.tap(find.byKey(const ValueKey('notification-n1')));
    await tester.pumpAndSettle();

    expect(repository.markedIds, isEmpty);
  });

  testWidgets('Mark as read failure displays error', (tester) async {
    repository.items = [notification()];
    repository.failMark = true;

    await openPage(tester);

    await tester.tap(find.byKey(const ValueKey('notification-n1')));
    await tester.pumpAndSettle();

    expect(find.text('Unable to open notification'), findsOneWidget);
    expect(screen(tester).isBusy, isFalse);
  });

  testWidgets('Different citizen cannot load notifications', (tester) async {
    roleService.setAuthenticatedUser(uid: 'citizen-2', role: UserRole.citizen);

    await openPage(tester);

    expect(repository.loadCalls, 0);
    expect(screen(tester).notifications, isEmpty);
    expect(screen(tester).hasError, isTrue);
  });

  testWidgets('Session invalidation clears notifications', (tester) async {
    repository.items = [notification()];

    await openPage(tester);

    expect(find.text('Notification n1'), findsOneWidget);

    roleService.clearMockUser();
    await tester.pumpAndSettle();

    expect(find.text('Notification n1'), findsNothing);
    expect(screen(tester).hasError, isTrue);
  });

  testWidgets('Nearby notification opens report map', (tester) async {
    repository.items = [
      notification(
        reportId: 'report-1',
        type: RasdNotificationType.nearbyReport,
      ),
    ];

    final destination = Uri.parse(reportMapLocation('report-1'));

    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => NotificationsPage(
            repository: repository,
            citizenId: 'citizen-1',
            isArabic: false,
          ),
        ),
        GoRoute(
          path: destination.path,
          builder: (context, state) =>
              const Scaffold(body: Text('Report map destination')),
        ),
      ],
    );

    addTearDown(router.dispose);

    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notification-n1')));
    await tester.pumpAndSettle();

    expect(find.text('Report map destination'), findsOneWidget);
    expect(repository.markedIds, ['n1']);
  });
}

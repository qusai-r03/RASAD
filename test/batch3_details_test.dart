import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/app/router.dart';
import 'package:city_issue_reporter/core/services/report_service.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:city_issue_reporter/models/user_role.dart';
import 'package:city_issue_reporter/features/complaints/logic/report_time.dart';
import 'package:city_issue_reporter/features/complaints/screens/report_details_screen.dart';
import 'package:city_issue_reporter/features/complaints/widgets/employee_report_editing_panel.dart';

class DetailStore implements ReportService {
  int reads = 0;
  int writes = 0;
  final saved = Completer<void>();
  bool approved = false;
  @override
  Future<void> updateReportPriority({
    required String reportId,
    required String priority,
  }) async {
    writes++;
    await saved.future;
  }

  bool deny = false;
  String? image;
  @override
  Future<ReportModel?> getReportById(String reportId) async {
    reads++;
    if (deny) throw StateError('private diagnostic');
    return ReportModel(
      reportId: reportId,
      citizenId: 'owner',
      category: 'pothole',
      aiPredictedCategory: 'stray_dogs',
      citizenSelectedCategory: 'garbage',
      officialCategory: null,
      reviewStatus: approved ? 'approved' : 'rejected',
      rejectionReason: 'صورة غير واضحة',
      description: 'بلاغ تجريبي',
      status: 'pending',
      priority: 'medium',
      latitude: 32,
      longitude: 35,
      createdAt: DateTime(2026, 12, 1, 14, 5),
      imageUrl: image,
    );
  }

  // City architecture mounts read-only panels alongside the detail view.
  // Keep this fixture offline while preserving the production service contract.
  @override
  Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  watchCorrectionRequests(String reportId) => Stream.value([]);

  @override
  Stream<List<Map<String, dynamic>>> watchLocationProposals(String reportId) =>
      Stream.value([]);

  @override
  bool get trustedLocationEnabled => true;

  @override
  Stream<List<EmployeeNote>> watchEmployeeNotes(String reportId) =>
      Stream.value([]);

  @override
  Future<List<Map<String, dynamic>>> loadReportAuditHistory(
    String reportId,
  ) async => [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('Arabic local date, midnight, noon and invalid time', () {
    expect(
      arabicReportTime(DateTime(2026, 12, 1, 0, 5)),
      '1 كانون الأول 2026 • 12:05 ص',
    );
    expect(arabicReportTime(DateTime(2026, 1, 2, 12, 30)), endsWith('12:30 م'));
    expect(reportTime('bad'), isNull);
  });
  Future<void> mount(WidgetTester t, DetailStore store) async {
    roleService.setAuthenticatedUser(uid: 'owner', role: UserRole.citizen);
    addTearDown(roleService.clearMockUser);
    await t.pumpWidget(
      MaterialApp(
        home: ReportDetailsScreen(reportId: 'r', service: store),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets(
    'citizen sees rejection and classifications without employee actions',
    (t) async {
      await mount(t, DetailStore());
      expect(find.text('صورة غير واضحة'), findsOneWidget);
      expect(find.text('No image attached'), findsOneWidget);
      await t.scrollUntilVisible(
        find.text('Review and classification'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await t.tap(find.text('Review and classification'));
      await t.pumpAndSettle();
      expect(find.text('Stray dogs'), findsOneWidget);
      expect(find.text('Official Category'), findsOneWidget);
      expect(find.byType(EmployeeReportEditingPanel), findsNothing);
      roleService.setAuthenticatedUser(uid: 'other', role: UserRole.citizen);
      await t.pumpAndSettle();
      expect(find.text('صورة غير واضحة'), findsNothing);
    },
  );
  testWidgets('private errors are hidden and retry refreshes report', (
    t,
  ) async {
    final store = DetailStore()..deny = true;
    await mount(t, store);
    expect(find.textContaining('private diagnostic'), findsNothing);
    store.deny = false;
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(store.reads, 2);
    expect(find.text('صورة غير واضحة'), findsOneWidget);
  });
  testWidgets('broken image does not block details', (t) async {
    await mount(
      t,
      DetailStore()..image = 'https://example.invalid/missing.jpg',
    );
    await t.pumpAndSettle();
    expect(find.textContaining('Unable to load the image'), findsOneWidget);
    expect(find.text('بلاغ تجريبي'), findsOneWidget);
  });

  testWidgets('employee priority lock and refresh after persistence', (
    t,
  ) async {
    final store = DetailStore()..approved = true;
    roleService.setAuthenticatedUser(uid: 'employee', role: UserRole.employee);
    addTearDown(roleService.clearMockUser);
    await t.pumpWidget(
      MaterialApp(
        home: ReportDetailsScreen(reportId: 'r', service: store),
      ),
    );
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Review and classification'),
      150,
      scrollable: find.byType(Scrollable).first,
    );
    await t.tap(find.text('Review and classification'));
    await t.pumpAndSettle();
    final save = find.text('Save Changes');
    await t.ensureVisible(save);
    await t.pumpAndSettle();
    final callback = t
        .widget<ElevatedButton>(
          find.widgetWithText(ElevatedButton, 'Save Changes'),
        )
        .onPressed!;
    callback();
    callback();
    await t.pump(const Duration(milliseconds: 350));
    await t.pump(const Duration(milliseconds: 350));
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text('Confirm'));
    await t.pump();
    await t.pump(const Duration(milliseconds: 400));
    expect(store.writes, 1);
    expect(store.reads, 1);
    store.saved.complete();
    await t.pumpAndSettle();
    expect(store.reads, 2);
  });
}

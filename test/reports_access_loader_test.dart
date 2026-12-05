import 'package:city_issue_reporter/features/complaints/logic/reports_access_loader.dart';
import 'package:city_issue_reporter/models/user_role.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late List<String> calls;
  late ReportsAccessLoader loader;

  setUp(() {
    calls = [];
    loader = ReportsAccessLoader(
      getCitizenReports: (id) async { calls.add('citizen:$id'); return <ReportModel>[]; },
      getEmployeeCityId: (id) async { calls.add('city:$id'); return 'amman'; },
      getEmployeeReports: (id) async { calls.add('cityReports:$id'); return <ReportModel>[]; },
      getLegacyMunicipalityId: (id) async { calls.add('municipality:$id'); return 'legacy'; },
      getLegacyReports: (id) async { calls.add('legacyReports:$id'); return <ReportModel>[]; },
    );
  });

  test('city preview requires both emulator and opt-in flags', () {
    for (final emulators in [false, true]) {
      for (final requested in [false, true]) {
        expect(ReportsAccessLoader.cityPreviewEnabled(useEmulators: emulators,
          cityRequested: requested), emulators && requested);
      }
    }
  });
  test('citizen reads own reports in either mode', () async {
    for (final mode in [false, true]) {
      calls.clear();
      await loader.load(userId: 'c', role: UserRole.citizen, useCity: mode);
      expect(calls, ['citizen:c']);
    }
  });
  test('legacy mode calls municipality methods only', () async {
    await loader.load(userId: 'e', role: UserRole.employee, useCity: false);
    expect(calls, ['municipality:e', 'legacyReports:legacy']);
  });
  test('city mode calls city methods only', () async {
    await loader.load(userId: 'e', role: UserRole.employee, useCity: true);
    expect(calls, ['city:e', 'cityReports:amman']);
  });
  test('missing city assignment does not fall back to municipality', () async {
    final failing = ReportsAccessLoader(
      getCitizenReports: loader.getCitizenReports,
      getEmployeeCityId: (_) async => throw StateError('Missing city'),
      getEmployeeReports: loader.getEmployeeReports,
      getLegacyMunicipalityId: loader.getLegacyMunicipalityId,
      getLegacyReports: loader.getLegacyReports,
    );
    await expectLater(failing.load(userId: 'e', role: UserRole.employee, useCity: true),
      throwsStateError);
    expect(calls, isEmpty);
  });
  test('city query failure does not fall back to municipality', () async {
    final failing = ReportsAccessLoader(
      getCitizenReports: loader.getCitizenReports,
      getEmployeeCityId: loader.getEmployeeCityId,
      getEmployeeReports: (_) async => throw StateError('Permission denied'),
      getLegacyMunicipalityId: loader.getLegacyMunicipalityId,
      getLegacyReports: loader.getLegacyReports,
    );
    await expectLater(failing.load(userId: 'e', role: UserRole.employee, useCity: true),
      throwsStateError);
    expect(calls, ['city:e']);
  });
  test('empty user ID rejected before any lookup', () async {
    await expectLater(loader.load(userId: ' ', role: UserRole.employee, useCity: true),
      throwsArgumentError);
    expect(calls, isEmpty);
  });
}

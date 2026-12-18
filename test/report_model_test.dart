import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/models/report_model.dart';

Map<String, dynamic> createReportData() {
  return {
    'reportId': 'RASD-TEST-001',
    'citizenId': 'citizenA',
    'municipalityId': 'amman',
    'category': 'pothole',
    'description': 'Test road damage',
    'status': 'pending',
    'priority': 'medium',
    'latitude': 31.9539,
    'longitude': 35.9106,
    'createdAt': Timestamp.fromDate(DateTime(2026, 11, 27)),
    'imageUrl': null,
  };
}

void main() {
  group('Official geographic correction', () {
    test('legacy records have no official location', () {
      final report = ReportModel.fromMap(createReportData(), 'legacy');
      expect(report.hasOfficialLocation, isFalse);
      expect(report.officialLatitude, isNull);
      expect(report.officialLongitude, isNull);
    });

    test('reads independent original and official location', () {
      final data = createReportData()..addAll({
        'officialLatitude': 31.97,
        'officialLongitude': 35.94,
        'officialAreaId': 'new-area',
        'officialAreaName': 'New area',
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.hasOfficialLocation, isTrue);
      expect(report.latitude, data['latitude']);
      expect(report.longitude, data['longitude']);
      expect(report.officialLatitude, 31.97);
      expect(report.officialLongitude, 35.94);
      expect(report.officialAreaId, 'new-area');
      expect(report.officialAreaName, 'New area');
      expect(ReportModel.fromMap(report.toSnapshotMap(), 'report')
          .toSnapshotMap(), report.toSnapshotMap());
      for (final key in ['officialLatitude', 'officialLongitude',
          'officialAreaId', 'officialAreaName']) {
        expect(report.toFirestore().containsKey(key), isFalse);
      }
    });

    test('valid corrected coordinates can have unknown area', () {
      final data = createReportData()..addAll({
        'areaId': 'old-area',
        'officialLatitude': 31.97,
        'officialLongitude': 35.94,
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.hasOfficialLocation, isTrue);
      expect(report.officialAreaId, isNull);
      expect(report.officialAreaName, isNull);
      expect(report.areaId, 'old-area');
    });

    test('invalid or incomplete coordinate pairs are not applied', () {
      for (final value in [null, '31.97', double.nan, double.infinity, 91]) {
        final data = createReportData()..addAll({
          'officialLatitude': value,
          'officialLongitude': 35.94,
        });
        expect(ReportModel.fromMap(data, 'report').hasOfficialLocation, isFalse);
      }
      final data = createReportData()..addAll({
        'officialLatitude': 31.97, 'officialLongitude': 181,
      });
      expect(ReportModel.fromMap(data, 'report').hasOfficialLocation, isFalse);
    });
  });


  group('ReportModel classification tests', () {
    test('reads trusted AI confidence and preserves snapshot round trip', () {
      final data = createReportData()..addAll({
        'aiPredictedCategory': 'garbage',
        'aiConfidence': 0.95,
        'citizenSelectedCategory': 'pothole',
        'officialCategory': 'damaged_sidewalk',
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.aiConfidence, 0.95);
      expect(report.aiPredictedCategory, 'garbage');
      expect(report.citizenSelectedCategory, 'pothole');
      expect(report.officialCategory, 'damaged_sidewalk');
      expect(report.toSnapshotMap()['aiConfidence'], 0.95);
      expect(
        ReportModel.fromMap(report.toSnapshotMap(), 'report').aiConfidence,
        0.95,
      );
      expect(report.toFirestore().containsKey('aiConfidence'), isFalse);
    });

    test('does not invent confidence for missing or malformed values', () {
      expect(ReportModel.fromMap(createReportData(), 'legacy').aiConfidence,
          isNull);
      for (final value in [null, '0.95', true, -0.1, 1.1, double.nan,
        double.infinity, double.negativeInfinity]) {
        final data = createReportData()..['aiConfidence'] = value;
        expect(ReportModel.fromMap(data, 'report').aiConfidence, isNull,
            reason: '$value');
      }
    });

    test('accepts integer and decimal confidence boundaries', () {
      for (final value in [0, 1, 0.5]) {
        final data = createReportData()..['aiConfidence'] = value;
        expect(ReportModel.fromMap(data, 'report').aiConfidence,
            value.toDouble());
      }
    });

    // Test 1: Backward compatibility with legacy reports.
    test('Reads legacy reports without new fields', () {
      final report = ReportModel.fromMap(createReportData(), 'RASD-TEST-001');

      expect(report.reportId, 'RASD-TEST-001');
      expect(report.category, 'pothole');
      expect(report.priority, 'medium');
      expect(report.status, 'pending');

      expect(report.aiPredictedCategory, isNull);
      expect(report.citizenSelectedCategory, isNull);
      expect(report.officialCategory, isNull);
      expect(report.reviewStatus, isNull);
    });

    // Test 2: Read three independent category values.
    test('Reads three independent categories', () {
      final data = createReportData();

      data.addAll({
        'aiPredictedCategory': 'garbage',
        'citizenSelectedCategory': 'pothole',
        'officialCategory': 'water_leak',
      });

      final report = ReportModel.fromMap(data, 'RASD-TEST-001');

      expect(report.aiPredictedCategory, 'garbage');
      expect(report.citizenSelectedCategory, 'pothole');
      expect(report.officialCategory, 'water_leak');
    });

    // Test 3: Review status is independent of report status.
    test('Reads employee review status', () {
      final data = createReportData();

      data['reviewStatus'] = 'approved';

      final report = ReportModel.fromMap(data, 'RASD-TEST-001');

      expect(report.reviewStatus, 'approved');
      expect(report.status, 'pending');
    });

    // Test 4: Null classification values.
    test('Handles null classification values', () {
      final data = createReportData();

      data.addAll({
        'aiPredictedCategory': null,
        'citizenSelectedCategory': null,
        'officialCategory': null,
        'reviewStatus': null,
      });

      final report = ReportModel.fromMap(data, 'RASD-TEST-001');

      expect(report.aiPredictedCategory, isNull);
      expect(report.citizenSelectedCategory, isNull);
      expect(report.officialCategory, isNull);
      expect(report.reviewStatus, isNull);
    });

    // Test 5: Empty or whitespace-only values.
    test('Handles empty and whitespace values', () {
      final data = createReportData();

      data.addAll({
        'aiPredictedCategory': '',
        'citizenSelectedCategory': '   ',
        'officialCategory': '',
        'reviewStatus': ' ',
      });

      final report = ReportModel.fromMap(data, 'RASD-TEST-001');

      expect(report.aiPredictedCategory, isNull);
      expect(report.citizenSelectedCategory, isNull);
      expect(report.officialCategory, isNull);
      expect(report.reviewStatus, isNull);
    });

    // Test 6: Invalid classification data types.
    test('Handles invalid classification data types', () {
      final data = createReportData();

      data.addAll({
        'aiPredictedCategory': 123,
        'citizenSelectedCategory': true,
        'officialCategory': [],
        'reviewStatus': {},
      });

      final report = ReportModel.fromMap(data, 'RASD-TEST-001');

      expect(report.aiPredictedCategory, isNull);
      expect(report.citizenSelectedCategory, isNull);
      expect(report.officialCategory, isNull);
      expect(report.reviewStatus, isNull);
    });

    // Test 7: Preserve existing Firestore serialization.
    test('Preserves existing Firestore serialization', () {
      final data = createReportData();

      data.addAll({
        'aiPredictedCategory': 'garbage',
        'citizenSelectedCategory': 'pothole',
        'officialCategory': 'pothole',
        'reviewStatus': 'approved',
      });

      final report = ReportModel.fromMap(data, 'RASD-TEST-001');

      final serialized = report.toFirestore();

      expect(serialized['category'], 'pothole');
      expect(serialized['priority'], 'medium');
      expect(serialized['status'], 'pending');

      expect(serialized.containsKey('aiPredictedCategory'), isFalse);

      expect(serialized.containsKey('citizenSelectedCategory'), isFalse);

      expect(serialized.containsKey('officialCategory'), isFalse);

      expect(serialized.containsKey('reviewStatus'), isFalse);
    });

    // Test 8: Use the Firestore document ID as a fallback.
    test('Uses document ID when reportId is missing', () {
      final data = createReportData();

      data.remove('reportId');

      final report = ReportModel.fromMap(data, 'FALLBACK-REPORT-ID');

      expect(report.reportId, 'FALLBACK-REPORT-ID');
    });
  });
  group('Unified geographic and history model', () {
    test('legacy municipality does not become a city assignment', () {
      final report = ReportModel.fromMap(createReportData(), 'legacy');
      expect(report.municipalityId, 'amman');
      expect(report.cityId, isNull);
      expect(report.cityName, isNull);
      expect(report.areaId, isNull);
      expect(report.areaName, isNull);
      expect(report.workStartedAt, isNull);
      expect(report.resolvedAt, isNull);
      expect(report.citizenConfirmedAt, isNull);
    });

    test('reads city and area independently of legacy municipality', () {
      final data = createReportData()..addAll({
        'cityId': 'irbid', 'cityName': 'Irbid',
        'areaId': 'area-a', 'areaName': 'Area A',
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.cityId, 'irbid');
      expect(report.cityName, 'Irbid');
      expect(report.areaId, 'area-a');
      expect(report.areaName, 'Area A');
      expect(report.municipalityId, 'amman');
    });

    test('city-only report remains valid without an area', () {
      final data = createReportData()..remove('municipalityId');
      data['cityId'] = 'amman';
      final report = ReportModel.fromMap(data, 'report');
      expect(report.cityId, 'amman');
      expect(report.areaId, isNull);
      expect(report.areaName, isNull);
      expect(report.municipalityId, isNull);
    });

    test('malformed geographic fields are not treated as valid assignments', () {
      for (final value in [null, '', '   ', ' amman ', 123, true]) {
        final data = createReportData()..addAll({
          'cityId': value, 'areaId': value, 'cityName': 123, 'areaName': false,
        });
        final report = ReportModel.fromMap(data, 'report');
        expect(report.cityId, isNull);
        expect(report.areaId, isNull);
        expect(report.cityName, isNull);
        expect(report.areaName, isNull);
      }
    });

    test('preserves three independent history timestamps', () {
      final started = DateTime.utc(2026, 11, 28);
      final resolved = DateTime.utc(2026, 11, 29);
      final confirmed = DateTime.utc(2026, 11, 30);
      final data = createReportData()..addAll({
        'workStartedAt': Timestamp.fromDate(started),
        'resolvedAt': Timestamp.fromDate(resolved),
        'citizenConfirmedAt': Timestamp.fromDate(confirmed),
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.workStartedAt!.isAtSameMomentAs(started), isTrue);
      expect(report.resolvedAt!.isAtSameMomentAs(resolved), isTrue);
      expect(report.citizenConfirmedAt!.isAtSameMomentAs(confirmed), isTrue);
    });

    test('malformed optional history timestamps are safely absent', () {
      final data = createReportData()..addAll({
        'workStartedAt': 'invalid', 'resolvedAt': 123, 'citizenConfirmedAt': true,
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.workStartedAt, isNull);
      expect(report.resolvedAt, isNull);
      expect(report.citizenConfirmedAt, isNull);
    });

    test('complete snapshot preserves geography classification and history', () {
      final data = createReportData()..addAll({
        'cityId': 'amman', 'cityName': 'Amman',
        'areaId': 'jubaiha', 'areaName': 'Jubaiha',
        'aiPredictedCategory': 'garbage', 'citizenSelectedCategory': 'pothole',
        'officialCategory': 'street_light', 'reviewStatus': 'approved',
        'workStartedAt': Timestamp.fromDate(DateTime.utc(2026, 11, 28)),
        'resolvedAt': Timestamp.fromDate(DateTime.utc(2026, 11, 29)),
        'citizenConfirmedAt': Timestamp.fromDate(DateTime.utc(2026, 11, 30)),
      });
      final snapshot = ReportModel.fromMap(data, 'report').toSnapshotMap();
      for (final entry in data.entries) {
        expect(snapshot[entry.key], entry.value, reason: entry.key);
      }
      final roundTrip = ReportModel.fromMap(snapshot, 'report');
      expect(roundTrip.toSnapshotMap(), snapshot);
    });

    test('legacy serialization does not expand protected write fields', () {
      final data = createReportData()..addAll({
        'cityId': 'amman', 'cityName': 'Amman',
        'areaId': 'jubaiha', 'areaName': 'Jubaiha',
        'reviewStatus': 'approved',
        'workStartedAt': Timestamp.fromDate(DateTime.utc(2026, 11, 28)),
      });
      final serialized = ReportModel.fromMap(data, 'report').toFirestore();
      for (final field in [
        'cityId', 'cityName', 'areaId', 'areaName', 'reviewStatus',
        'workStartedAt', 'resolvedAt', 'citizenConfirmedAt',
      ]) {
        expect(serialized.containsKey(field), isFalse, reason: field);
      }
    });
  });

  group('Atomic review metadata', () {
    test('legacy report has no review metadata', () {
      final report = ReportModel.fromMap(createReportData(), 'legacy');
      expect(report.reviewedBy, isNull);
      expect(report.reviewedAt, isNull);
      expect(report.rejectionReason, isNull);
    });

    test('reads and round trips rejection metadata', () {
      final timestamp = Timestamp.fromDate(DateTime.utc(2026, 12, 5));
      final data = createReportData()..addAll({
        'reviewStatus': 'rejected',
        'reviewedBy': 'employeeA',
        'reviewedAt': timestamp,
        'rejectionReason': 'Duplicate complaint',
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.reviewedBy, 'employeeA');
      expect(report.rejectionReason, 'Duplicate complaint');
      expect(report.toSnapshotMap()['reviewedAt'], timestamp);
      expect(ReportModel.fromMap(report.toSnapshotMap(), 'report').rejectionReason,
          'Duplicate complaint');
    });

    test('malformed review metadata is safely absent', () {
      final data = createReportData()..addAll({
        'reviewedBy': 42,
        'reviewedAt': 'invalid',
        'rejectionReason': true,
      });
      final report = ReportModel.fromMap(data, 'report');
      expect(report.reviewedBy, isNull);
      expect(report.reviewedAt, isNull);
      expect(report.rejectionReason, isNull);
    });

    test('legacy write serializer excludes review metadata', () {
      final data = createReportData()..addAll({
        'reviewedBy': 'employeeA',
        'reviewedAt': Timestamp.now(),
        'rejectionReason': 'Duplicate complaint',
      });
      final map = ReportModel.fromMap(data, 'report').toFirestore();
      for (final key in ['reviewedBy', 'reviewedAt', 'rejectionReason']) {
        expect(map.containsKey(key), isFalse);
      }
    });
  });

}

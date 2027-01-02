import 'package:city_issue_reporter/core/services/city_employee_home_service.dart';
import 'package:city_issue_reporter/features/home/widgets/area_statistics_section.dart';
import 'package:city_issue_reporter/models/report_model.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Amman statistics group ADM3 ids and prefer official locations', () {
    ReportModel report(String id, Map<String, dynamic> changes) =>
        ReportModel.fromMap({
          'citizenId': 'test',
          'cityId': 'amman',
          'cityName': 'عمّان',
          'areaId': 'JO11041',
          'areaName': 'الجامعة',
          'status': 'pending',
          'reviewStatus': 'approved',
          'officialCategory': 'pothole',
          'priority': 'medium',
          'description': 'test',
          'latitude': 32.015,
          'longitude': 35.873,
          'createdAt': Timestamp.fromMillisecondsSinceEpoch(0),
          ...changes,
        }, id);
    final reports = [
      report('first', {}),
      report('second', {
        'reviewStatus': 'awaiting_review',
        'officialCategory': null,
      }),
      report('corrected', {
        'officialLatitude': 31.952,
        'officialLongitude': 35.934,
        'officialAreaId': 'JO11011',
        'officialAreaName': 'قصبة عمان',
      }),
      report('legacy', {'areaId': null, 'areaName': null}),
    ];
    final groups = EmployeeHomeService.aggregateByArea(reports);
    final section = AreaStatisticsSection.fromHomeData(
      EmployeeHomeData(
        cityId: 'amman',
        cityName: 'عمّان',
        reports: reports,
        awaitingReviewCount: 1,
        pendingCount: 3,
        inProgressCount: 0,
        resolvedCount: 0,
        rejectedCount: 0,
        areaStatistics: groups,
        unassignedAreaCount: 1,
      ),
    );
    expect(section.statistics.length, 2);
    final university = section.statistics.singleWhere(
      (a) => a.areaId == 'JO11041',
    );
    expect(university.reportCount, 2);
    expect(university.approvedCount, 1);
    expect(university.awaitingReviewCount, 1);
    expect(
      section.statistics
          .singleWhere((a) => a.areaName == 'قصبة عمان')
          .reportCount,
      1,
    );
    expect(section.unassignedAreaCount, 1);
    expect(section.overallTopCategoryCount, 3);
  });
}

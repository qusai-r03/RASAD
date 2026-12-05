# Approved category statistics contract (Member 3 / Member 1)

Use ReportModel.approvedStatisticsCategory for official category charts and rankings. It returns a supported officialCategory only when reviewStatus is approved; otherwise null. Do not replace null with the AI prediction, citizen selection, or legacy category in an approved-category chart. Missing or invalid official categories should be counted separately for data quality if needed.

This policy is separate from the dashboard's operational status counters and area totals. The team must define whether those counters include unreviewed/rejected reports; this change does not alter them. Area statistics group authorized city reports by areaId, not areaName; reports with no area can be counted separately. Fetch the authenticated employee's city using getEmployeeCityAssignment and query getEmployeeReports(cityId). City filtering is not a substitute for Firestore Rules. Do not enable production city queries until migration and rules are ready.

Example:
```dart
final counts = <String, int>{};
for (final report in authorizedCityReports) {
  final category = report.approvedStatisticsCategory;
  if (category != null) {
    counts.update(category, (count) => count + 1, ifAbsent: () => 1);
  }
}
```

For a per-area category ranking, apply the same getter within each area group. This contract does not change any Member 1 files.

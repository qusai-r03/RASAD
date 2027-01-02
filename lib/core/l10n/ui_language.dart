import 'city_names.dart' as cities;

import 'package:flutter/material.dart';

import '../../models/report_categories.dart';

extension UiLanguage on BuildContext {
  bool get isArabic => Localizations.localeOf(this).languageCode == 'ar';

  String bi(String arabic, String english) {
    return isArabic ? arabic : english;
  }

  IconData get uiChevron => isArabic ? Icons.chevron_left : Icons.chevron_right;

  String categoryLabel(String? category) {
    if (isArabic) {
      return ReportCategories.label(category);
    }

    return switch (category?.trim().toLowerCase()) {
      'pothole' => 'Road potholes',
      'garbage' => 'Garbage',
      'damaged_sidewalk' => 'Damaged sidewalks',
      'stray_dogs' => 'Stray dogs',
      'street_light' => 'Street lighting',
      'water_leak' => 'Water leakage',
      _ => 'Unknown category',
    };
  }
}

extension CityNameLocalization on BuildContext {
  String cityLabel(String? name) => cities.localizedCity(name, isArabic);
}

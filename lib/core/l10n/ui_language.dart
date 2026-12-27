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
  String cityLabel(String? name) {
    final value = name?.trim() ?? '';

    return switch (value.toLowerCase()) {
      'عمان' || 'عمّان' || 'amman' => bi('عمّان', 'Amman'),

      'إربد' || 'اربد' || 'irbid' => bi('إربد', 'Irbid'),

      'الزرقاء' || 'zarqa' => bi('الزرقاء', 'Zarqa'),

      'السلط' || 'salt' => bi('السلط', 'Salt'),

      'مادبا' || 'مأدبا' || 'madaba' => bi('مادبا', 'Madaba'),

      'المفرق' || 'mafraq' => bi('المفرق', 'Mafraq'),

      'جرش' || 'jerash' => bi('جرش', 'Jerash'),

      'عجلون' || 'ajloun' => bi('عجلون', 'Ajloun'),

      'الكرك' || 'karak' => bi('الكرك', 'Karak'),

      'الطفيلة' || 'tafilah' => bi('الطفيلة', 'Tafilah'),

      'معان' || 'maan' || "ma'an" => bi('معان', "Ma'an"),

      'العقبة' || 'aqaba' => bi('العقبة', 'Aqaba'),

      _ => value,
    };
  }
}

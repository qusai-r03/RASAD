import 'package:flutter/material.dart' show IconData, Icons;

/// Wire keys remain unchanged when labels are translated.
abstract final class ReportCategories {
  static const current = {
    'pothole',
    'garbage',
    'damaged_sidewalk',
    'stray_dogs',
  };
  static const readable = {...current, 'street_light', 'water_leak'};

  static const _labels = {
    'pothole': 'حفر الطرق',
    'garbage': 'النفايات',
    'damaged_sidewalk': 'الأرصفة المتضررة',
    'stray_dogs': 'الكلاب الضالة',
    'street_light': 'إنارة الشوارع',
    'water_leak': 'تسرب المياه',
  };

  static String label(String? key) =>
      _labels[key?.trim().toLowerCase()] ?? 'تصنيف غير معروف';

  static IconData icon(String? key) => switch (key?.trim().toLowerCase()) {
    'pothole' => Icons.edit_road_rounded,
    'garbage' => Icons.delete_outline,
    'damaged_sidewalk' => Icons.directions_walk,
    'stray_dogs' => Icons.pets,
    'street_light' => Icons.lightbulb_outline,
    'water_leak' => Icons.water_drop_outlined,
    _ => Icons.help_outline,
  };

  static String submissionKey(String input) {
    final value = input.trim();
    for (final key in current) {
      if (value == key || value == label(key)) return key;
    }
    return switch (value) {
      'حفرة في الطريق' => 'pothole',
      'نفايات متراكمة' => 'garbage',
      _ => throw const FormatException('تصنيف غير مدعوم'),
    };
  }
}

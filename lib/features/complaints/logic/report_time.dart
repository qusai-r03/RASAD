import 'package:cloud_firestore/cloud_firestore.dart';

DateTime? reportTime(Object? raw) {
  if (raw is Timestamp) return raw.toDate();
  if (raw is DateTime) return raw;
  if (raw is String) return DateTime.tryParse(raw);
  return null;
}

String arabicReportTime(DateTime date) {
  final local = date.toLocal();
  const months = [
    'كانون الثاني',
    'شباط',
    'آذار',
    'نيسان',
    'أيار',
    'حزيران',
    'تموز',
    'آب',
    'أيلول',
    'تشرين الأول',
    'تشرين الثاني',
    'كانون الأول',
  ];
  final hour = local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  return '${local.day} ${months[local.month - 1]} ${local.year} • ${hour == 0 ? 12 : hour}:$minute ${local.hour < 12 ? 'ص' : 'م'}';
}

String localizedReportTime(DateTime date, {required bool isArabic}) {
  if (isArabic) {
    return arabicReportTime(date);
  }

  final local = date.toLocal();

  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final hour = local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final period = local.hour < 12 ? 'AM' : 'PM';

  return '${local.day} ${months[local.month - 1]} ${local.year} • ${hour == 0 ? 12 : hour}:$minute $period';
}

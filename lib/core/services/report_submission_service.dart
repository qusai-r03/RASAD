import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

import '../../models/report_categories.dart';
import '../config/city_runtime.dart';

const realSubmissionEnabled = CityRuntime.realSubmissionEnabled;

String canonicalSubmissionCategory(String value) =>
    ReportCategories.submissionKey(value);

Uri submissionEndpoint({
  required bool emulator,
  required String baseUrl,
  bool android = false,
}) {
  if (emulator) {
    return Uri.parse(android
        ? 'http://10.0.2.2:8000/reports/'
        : 'http://127.0.0.1:8000/reports/');
  }
  final uri = Uri.tryParse(baseUrl);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    throw const FormatException('يجب إعداد عنوان HTTPS للخادم');
  }
  final path = uri.path.replaceAll(RegExp(r'/+$'), '');
  return uri.replace(path: '$path/reports/');
}

class ReportSubmissionException extends FormatException {
  final int statusCode;
  const ReportSubmissionException(super.message, this.statusCode);
}

class ReportSubmissionService {
  Future<String> submitReport({
    required XFile image,
    required String category,
    required String description,
    required double latitude,
    required double longitude,
    String? predictionId,
    String? expectedOwnerId,
  }) async {
    if (!realSubmissionEnabled ||
        !CityRuntime.allowsProject(Firebase.app().options.projectId)) {
      throw const FormatException('إرسال البلاغ غير مفعل لهذا المشروع');
    }
    if (!latitude.isFinite ||
        !longitude.isFinite ||
        latitude.abs() > 90 ||
        longitude.abs() > 180 ||
        description.length > 2000) {
      throw const FormatException('بيانات البلاغ غير صالحة');
    }
    final normalizedCategory = canonicalSubmissionCategory(category);
    const baseUrl = CityRuntime.apiBaseUrl;
    final endpoint = submissionEndpoint(
      emulator: CityRuntime.useEmulators,
      baseUrl: baseUrl,
      android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
    );
    final user = FirebaseAuth.instance.currentUser;
    if (expectedOwnerId != null && user?.uid != expectedOwnerId) {
      throw const FormatException('تغيرت جلسة الدخول. يرجى إعادة اختيار الصورة');
    }
    final token = await user?.getIdToken();
    if (token == null || token.isEmpty) {
      throw const FormatException('يرجى تسجيل الدخول مجدداً');
    }
    final length = await image.length();
    if (length == 0 || length > 5 * 1024 * 1024) {
      throw const FormatException(
        'حجم الصورة غير صالح (الحد الأقصى 5 ميغابايت)',
      );
    }
    final type =
        image.mimeType ??
        switch (image.name.split('.').last.toLowerCase()) {
          'jpg' || 'jpeg' => 'image/jpeg',
          'png' => 'image/png',
          'webp' => 'image/webp',
          _ => '',
        };
    if (!{'image/jpeg', 'image/png', 'image/webp'}.contains(type)) {
      throw const FormatException('اختَر صورة JPG أو PNG أو WebP');
    }
    final bytes = await image.readAsBytes();
    if (bytes.isEmpty ||
        bytes.length > 5 * 1024 * 1024 ||
        FirebaseAuth.instance.currentUser?.uid != user?.uid) {
      throw const FormatException('الصورة أو جلسة الدخول غير صالحة');
    }
    final request = http.MultipartRequest('POST', endpoint)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..fields.addAll({
        'category': normalizedCategory,
        'predictionId': ?predictionId,
        'description': description,
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
      })
      ..files.add(
        http.MultipartFile.fromBytes(
          'image',
          bytes,
          filename: image.name,
          contentType: MediaType.parse(type),
        ),
      );
    final client = http.Client();
    late final http.Response response;
    try {
      response = await http.Response.fromStream(
        await client.send(request).timeout(const Duration(seconds: 90)),
      ).timeout(const Duration(seconds: 90));
    } finally {
      client.close();
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode ~/ 100 != 2) {
      final detail = body is Map ? body['detail'] : null;
      throw ReportSubmissionException(
        detail is String ? detail : 'تعذر إرسال البلاغ',
        response.statusCode,
      );
    }
    if (body is! Map ||
        body['success'] != true ||
        body['reportId'] is! String ||
        !RegExp(r'^[A-Za-z0-9]+$').hasMatch(body['reportId'] as String)) {
      throw const FormatException('تعذر تأكيد الإرسال. تحقق من شكاواي');
    }
    if (FirebaseAuth.instance.currentUser?.uid != user?.uid) {
      throw const FormatException('تغيرت جلسة الدخول');
    }
    return body['reportId'] as String;
  }
}

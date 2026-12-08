import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import '../config/city_runtime.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

const realSubmissionEnabled = CityRuntime.city &&
    bool.fromEnvironment('ENABLE_REAL_SUBMISSION');

String canonicalSubmissionCategory(String value) => switch (value.trim()) {
  'حفرة في الطريق' || 'pothole' => 'pothole',
  'نفايات متراكمة' || 'garbage' => 'garbage',
  'إنارة شوارع' || 'street_light' => 'street_light',
  'تسرب مياه' || 'water_leak' => 'water_leak',
  _ => throw const FormatException('تصنيف غير مدعوم'),
};

Uri submissionEndpoint({required bool emulator, required String baseUrl}) {
  if (emulator) return Uri.parse('http://127.0.0.1:8000/reports/');
  final uri = Uri.tryParse(baseUrl);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty ||
      uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    throw const FormatException('يجب إعداد عنوان HTTPS للخادم');
  }
  return Uri.parse('${baseUrl.replaceAll(RegExp(r'/+
  Future<String> submitReport({
    required XFile image,
    required String category,
    required String description,
    required double latitude,
    required double longitude,
  }) async {
    if (!realSubmissionEnabled || !CityRuntime.allowsProject(Firebase.app().options.projectId)) {
      throw const FormatException('إرسال البلاغ غير مفعل لهذا المشروع');
    }
    if (!latitude.isFinite || !longitude.isFinite || latitude.abs() > 90 ||
        longitude.abs() > 180 || description.length > 2000) {
      throw const FormatException('بيانات البلاغ غير صالحة');
    }
    final normalizedCategory = canonicalSubmissionCategory(category);
    const baseUrl = String.fromEnvironment('RASD_API_URL');
    final endpoint = submissionEndpoint(emulator: CityRuntime.useEmulators, baseUrl: baseUrl);
    final user = FirebaseAuth.instance.currentUser;
    final token = await user?.getIdToken();
    if (token == null || token.isEmpty) throw const FormatException('يرجى تسجيل الدخول مجدداً');
    final length = await image.length();
    if (length == 0) throw const FormatException('الصورة فارغة');
    if (length > 5 * 1024 * 1024) {
      throw const FormatException('يجب ألا يتجاوز حجم الصورة 5 ميغابايت');
    }
    final type = image.mimeType ?? switch (image.name.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => '',
    };
    if (!{'image/jpeg', 'image/png', 'image/webp'}.contains(type)) {
      throw const FormatException('اختَر صورة JPG أو PNG أو WebP');
    }
    final bytes = await image.readAsBytes();
    if (bytes.isEmpty || bytes.length > 5 * 1024 * 1024 ||
        FirebaseAuth.instance.currentUser?.uid != user?.uid) {
      throw const FormatException('الصورة أو جلسة الدخول غير صالحة');
    }
    final request = http.MultipartRequest('POST', endpoint)
      ..headers['Authorization'] = 'Bearer $token'
      ..fields.addAll({
        'category': normalizedCategory,
        'description': description,
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
      })
      ..files.add(http.MultipartFile.fromBytes('image', bytes,
          filename: image.name, contentType: MediaType.parse(type)));
    final client = http.Client();
    late final http.Response response;
    try {
      response = await http.Response.fromStream(await client.send(request)
          .timeout(const Duration(seconds: 60))).timeout(const Duration(seconds: 60));
    } finally {
      client.close();
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode ~/ 100 != 2) {
      final detail = body is Map ? body['detail'] : null;
      throw FormatException(detail is String ? detail : 'تعذر إرسال البلاغ');
    }
    if (body is! Map || body['success'] != true || body['reportId'] is! String ||
        !RegExp(r'^[A-Za-z0-9]+ {
      throw const FormatException('تعذر تأكيد الإرسال. تحقق من شكاواي');
    }
    return body['reportId'] as String;
  }
}
), '')}/reports/');
}

class ReportSubmissionService {
  Future<String> submitReport({
    required XFile image,
    required String category,
    required String description,
    required double latitude,
    required double longitude,
  }) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null || token.isEmpty) throw const FormatException('يرجى تسجيل الدخول مجدداً');
    final length = await image.length();
    if (length == 0) throw const FormatException('الصورة فارغة');
    if (length > 5 * 1024 * 1024) {
      throw const FormatException('يجب ألا يتجاوز حجم الصورة 5 ميغابايت');
    }
    final type = image.mimeType ?? switch (image.name.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => '',
    };
    if (!{'image/jpeg', 'image/png', 'image/webp'}.contains(type)) {
      throw const FormatException('اختَر صورة JPG أو PNG أو WebP');
    }
    const baseUrl = String.fromEnvironment('RASD_API_URL',
        defaultValue: String.fromEnvironment('API_BASE_URL', defaultValue: 'http://127.0.0.1:8000'));
    final endpoint = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final request = http.MultipartRequest('POST', Uri.parse('$endpoint/reports/'))
      ..headers['Authorization'] = 'Bearer $token'
      ..fields.addAll({
        'category': category,
        'description': description,
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
      })
      ..files.add(http.MultipartFile.fromBytes('image', await image.readAsBytes(),
          filename: image.name, contentType: MediaType.parse(type)));
    final response = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 60)));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode ~/ 100 != 2) {
      final detail = body is Map ? body['detail'] : null;
      throw FormatException(detail is String ? detail : 'تعذر إرسال البلاغ');
    }
    if (body is! Map || body['success'] != true || body['reportId'] is! String) {
      throw const FormatException('تعذر تأكيد الإرسال. تحقق من شكاواي');
    }
    return body['reportId'] as String;
  }
}
).hasMatch(body['reportId'] as String)) {
      throw const FormatException('تعذر تأكيد الإرسال. تحقق من شكاواي');
    }
    return body['reportId'] as String;
  }
}
), '')}/reports/');
}

class ReportSubmissionService {
  Future<String> submitReport({
    required XFile image,
    required String category,
    required String description,
    required double latitude,
    required double longitude,
  }) async {
    final token = await FirebaseAuth.instance.currentUser?.getIdToken();
    if (token == null || token.isEmpty) throw const FormatException('يرجى تسجيل الدخول مجدداً');
    final length = await image.length();
    if (length == 0) throw const FormatException('الصورة فارغة');
    if (length > 5 * 1024 * 1024) {
      throw const FormatException('يجب ألا يتجاوز حجم الصورة 5 ميغابايت');
    }
    final type = image.mimeType ?? switch (image.name.split('.').last.toLowerCase()) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => '',
    };
    if (!{'image/jpeg', 'image/png', 'image/webp'}.contains(type)) {
      throw const FormatException('اختَر صورة JPG أو PNG أو WebP');
    }
    const baseUrl = String.fromEnvironment('RASD_API_URL',
        defaultValue: String.fromEnvironment('API_BASE_URL', defaultValue: 'http://127.0.0.1:8000'));
    final endpoint = baseUrl.replaceAll(RegExp(r'/+$'), '');
    final request = http.MultipartRequest('POST', Uri.parse('$endpoint/reports/'))
      ..headers['Authorization'] = 'Bearer $token'
      ..fields.addAll({
        'category': category,
        'description': description,
        'latitude': latitude.toString(),
        'longitude': longitude.toString(),
      })
      ..files.add(http.MultipartFile.fromBytes('image', await image.readAsBytes(),
          filename: image.name, contentType: MediaType.parse(type)));
    final response = await http.Response.fromStream(await request.send().timeout(const Duration(seconds: 60)));
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode ~/ 100 != 2) {
      final detail = body is Map ? body['detail'] : null;
      throw FormatException(detail is String ? detail : 'تعذر إرسال البلاغ');
    }
    if (body is! Map || body['success'] != true || body['reportId'] is! String) {
      throw const FormatException('تعذر تأكيد الإرسال. تحقق من شكاواي');
    }
    return body['reportId'] as String;
  }
}

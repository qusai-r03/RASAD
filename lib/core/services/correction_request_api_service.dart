import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../config/city_runtime.dart';

const correctionApiEnabled =
    CityRuntime.corrections &&
    bool.fromEnvironment('ENABLE_CORRECTION_IMAGE_API');

class CorrectionApiException implements Exception {
  final String message;
  final int? statusCode;

  const CorrectionApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class CorrectionSubmissionResult {
  final String reportId;
  final String requestId;
  final bool hasImage;

  const CorrectionSubmissionResult({
    required this.reportId,
    required this.requestId,
    required this.hasImage,
  });
}

class CorrectionImageResult {
  final Uri imageUrl;
  final DateTime expiresAt;

  const CorrectionImageResult({
    required this.imageUrl,
    required this.expiresAt,
  });

  bool get isExpired => !DateTime.now().isBefore(expiresAt);
}

class CorrectionRequestApiService {
  static const int maxImageBytes = 5 * 1024 * 1024;

  static const Duration _timeout = Duration(seconds: 60);

  static const Set<String> _allowedReasons = {
    'incorrect_category',
    'incorrect_status',
    'incorrect_location',
    'other',
  };

  final http.Client Function() _clientFactory;

  CorrectionRequestApiService({http.Client Function()? clientFactory})
    : _clientFactory = clientFactory ?? (() => http.Client());

  static Uri buildEndpoint({
    required String reportId,
    String? requestId,
    required bool emulator,
    required bool android,
    required String baseUrl,
  }) {
    final validId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

    if (!validId.hasMatch(reportId)) {
      throw const CorrectionApiException('رقم البلاغ غير صالح.');
    }

    if (requestId != null && !validId.hasMatch(requestId)) {
      throw const CorrectionApiException('رقم طلب التصحيح غير صالح.');
    }

    final Uri base;

    if (emulator) {
      base = Uri.parse(
        android ? 'http://10.0.2.2:8000' : 'http://127.0.0.1:8000',
      );
    } else {
      final parsed = Uri.tryParse(baseUrl);

      if (parsed == null ||
          parsed.scheme != 'https' ||
          parsed.host.isEmpty ||
          parsed.userInfo.isNotEmpty ||
          parsed.hasQuery ||
          parsed.hasFragment) {
        throw const CorrectionApiException(
          'عنوان خادم طلبات التصحيح غير صالح.',
        );
      }

      base = parsed;
    }

    final prefix = base.path.replaceAll(RegExp(r'/+$'), '');

    final suffix = requestId == null ? '' : '/$requestId/image';

    return base.replace(
      path: '$prefix/reports/$reportId/correction-requests$suffix',
    );
  }

  Uri _endpoint(String reportId, {String? requestId}) {
    return buildEndpoint(
      reportId: reportId,
      requestId: requestId,
      emulator: CityRuntime.useEmulators,
      android: !kIsWeb && defaultTargetPlatform == TargetPlatform.android,
      baseUrl: const String.fromEnvironment('RASD_API_URL'),
    );
  }

  void _ensureEnabled() {
    if (!correctionApiEnabled ||
        !CityRuntime.allowsProject(Firebase.app().options.projectId)) {
      throw const CorrectionApiException('خدمة صور طلبات التصحيح غير مفعلة.');
    }
  }

  Future<({String uid, String token})> _authenticate() async {
    _ensureEnabled();

    final user = FirebaseAuth.instance.currentUser;

    if (user == null) {
      throw const CorrectionApiException('يرجى تسجيل الدخول مجدداً.');
    }

    final token = await user.getIdToken();

    if (token == null ||
        token.isEmpty ||
        FirebaseAuth.instance.currentUser?.uid != user.uid) {
      throw const CorrectionApiException('تعذر التحقق من جلسة تسجيل الدخول.');
    }

    return (uid: user.uid, token: token);
  }

  void _verifySession(String uid) {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw const CorrectionApiException('تغيرت جلسة تسجيل الدخول.');
    }
  }

  static String detectImageMimeType(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maxImageBytes) {
      throw const CorrectionApiException(
        'حجم الصورة غير صالح. الحد الأقصى 5 ميغابايت.',
      );
    }

    // JPEG signature.
    if (bytes.length >= 3 &&
        bytes[0] == 0xFF &&
        bytes[1] == 0xD8 &&
        bytes[2] == 0xFF) {
      return 'image/jpeg';
    }

    // PNG signature.
    if (bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A) {
      return 'image/png';
    }

    // WebP signature.
    if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      return 'image/webp';
    }

    throw const CorrectionApiException(
      'صيغة الصورة غير مدعومة. استخدم JPEG أو PNG أو WebP.',
    );
  }

  static String _errorMessage(int statusCode) {
    return switch (statusCode) {
      400 => 'بيانات الطلب أو الصورة غير صالحة.',
      401 => 'انتهت جلسة تسجيل الدخول.',
      403 => 'ليس لديك صلاحية لتنفيذ هذا الإجراء.',
      404 => 'الطلب أو الصورة غير موجودة.',
      409 => 'يوجد تعارض في حالة الطلب.',
      413 => 'حجم الصورة أكبر من الحد المسموح.',
      422 => 'بيانات طلب التصحيح غير مكتملة.',
      429 => 'طلبات كثيرة. حاول مجدداً لاحقاً.',
      502 => 'تعذر الاتصال بخدمة تخزين الصور.',
      503 => 'الخدمة غير متاحة أو تعذر تأكيد حفظ الطلب.',
      _ => 'حدث خطأ أثناء الاتصال بالخادم.',
    };
  }

  Map<String, dynamic> _decodeResponse(
    http.Response response, {
    required int expectedStatus,
  }) {
    if (response.statusCode != expectedStatus) {
      throw CorrectionApiException(
        _errorMessage(response.statusCode),
        statusCode: response.statusCode,
      );
    }

    final dynamic decoded;

    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } catch (_) {
      throw const CorrectionApiException('استجابة الخادم غير صالحة.');
    }

    if (decoded is! Map<String, dynamic> || decoded['success'] != true) {
      throw const CorrectionApiException('تعذر تأكيد نجاح العملية.');
    }

    return decoded;
  }

  Future<http.Response> _send(
    http.BaseRequest request, {
    bool submitting = false,
  }) async {
    final client = _clientFactory();

    try {
      final streamed = await client.send(request).timeout(_timeout);

      return await http.Response.fromStream(streamed).timeout(_timeout);
    } on TimeoutException {
      throw CorrectionApiException(
        submitting
            ? 'انتهت مهلة الاتصال. تحقق من قائمة طلباتك قبل إعادة الإرسال.'
            : 'انتهت مهلة الاتصال بالخادم.',
      );
    } on http.ClientException {
      throw CorrectionApiException(
        submitting
            ? 'انقطع الاتصال. تحقق من قائمة طلباتك قبل إعادة الإرسال.'
            : 'تعذر الاتصال بالخادم.',
      );
    } finally {
      client.close();
    }
  }

  Future<CorrectionSubmissionResult> submitCorrectionRequest({
    required String reportId,
    required String reasonType,
    required String reason,
    Uint8List? imageBytes,
  }) async {
    final trimmedReason = reason.trim();

    if (!_allowedReasons.contains(reasonType) ||
        trimmedReason.isEmpty ||
        trimmedReason.runes.length > 500) {
      throw const CorrectionApiException('نوع الخطأ أو شرح المشكلة غير صالح.');
    }

    final mimeType = imageBytes == null
        ? null
        : detectImageMimeType(imageBytes);

    final session = await _authenticate();

    final request = http.MultipartRequest('POST', _endpoint(reportId))
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer ${session.token}'
      ..fields['reasonType'] = reasonType
      ..fields['reason'] = trimmedReason;

    if (imageBytes != null && mimeType != null) {
      final extension = switch (mimeType) {
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        _ => throw const CorrectionApiException('صيغة الصورة غير مدعومة.'),
      };

      request.files.add(
        http.MultipartFile.fromBytes(
          'image',
          imageBytes,
          filename: 'correction-evidence.$extension',
          contentType: MediaType.parse(mimeType),
        ),
      );
    }

    _verifySession(session.uid);

    final response = await _send(request, submitting: true);

    _verifySession(session.uid);

    final body = _decodeResponse(response, expectedStatus: 201);

    final requestId = body['requestId'];
    final hasImage = body['hasImage'];

    if (body['reportId'] != reportId ||
        requestId is! String ||
        !RegExp(r'^[A-Za-z0-9]{20}$').hasMatch(requestId) ||
        body['status'] != 'pending' ||
        hasImage is! bool ||
        hasImage != (imageBytes != null)) {
      throw const CorrectionApiException(
        'تعذر تأكيد حفظ الطلب. تحقق من قائمة طلباتك قبل إعادة الإرسال.',
      );
    }

    return CorrectionSubmissionResult(
      reportId: reportId,
      requestId: requestId,
      hasImage: hasImage,
    );
  }

  Future<CorrectionImageResult> getCorrectionImage({
    required String reportId,
    required String requestId,
  }) async {
    final session = await _authenticate();

    final request =
        http.Request('GET', _endpoint(reportId, requestId: requestId))
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer ${session.token}'
          ..headers['Cache-Control'] = 'no-store';

    _verifySession(session.uid);

    final requestedAt = DateTime.now();

    final response = await _send(request);

    _verifySession(session.uid);

    final body = _decodeResponse(response, expectedStatus: 200);

    final rawUrl = body['imageUrl'];
    final expiresIn = body['expiresIn'];

    if (rawUrl is! String ||
        expiresIn is! int ||
        expiresIn <= 0 ||
        expiresIn > 300) {
      throw const CorrectionApiException('بيانات رابط الصورة غير صالحة.');
    }

    final url = Uri.tryParse(rawUrl);

    final localEvidence =
        CityRuntime.useEmulators &&
        url != null &&
        url.scheme == 'http' &&
        url.host == '127.0.0.1' &&
        url.port == 8000 &&
        url.path.startsWith('/private-evidence/');

    if (url == null ||
        (url.scheme != 'https' && !localEvidence) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasFragment) {
      throw const CorrectionApiException('رابط الصورة غير آمن.');
    }

    final result = CorrectionImageResult(
      imageUrl: url,
      expiresAt: requestedAt.add(Duration(seconds: expiresIn)),
    );

    if (result.isExpired) {
      throw const CorrectionApiException(
        'انتهت صلاحية رابط الصورة. حاول مجدداً.',
      );
    }

    return result;
  }
}

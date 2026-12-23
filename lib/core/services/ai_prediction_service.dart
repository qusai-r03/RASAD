import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../../models/ai_prediction_model.dart';

class AiPredictionException implements Exception {
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  const AiPredictionException(
    this.message, {
    this.statusCode,
    this.retryAfterSeconds,
  });

  @override
  String toString() => message;
}

class AiPredictionService {
  static const int maxImageBytes = 5 * 1024 * 1024;

  static const Duration requestTimeout = Duration(seconds: 90);

  static const Set<String> allowedMimeTypes = {
    'image/jpeg',
    'image/png',
    'image/webp',
  };

  final Uri endpoint;
  final bool useEmulators;

  final http.Client Function() _clientFactory;
  final Future<String?> Function() _tokenProvider;
  final String? Function() _currentUidProvider;
  final String Function() _projectIdProvider;
  final DateTime Function() _clock;

  AiPredictionService({
    required String baseUrl,
    required this.useEmulators,
    bool? isAndroid,
    http.Client Function()? clientFactory,
    Future<String?> Function()? tokenProvider,
    String? Function()? currentUidProvider,
    String Function()? projectIdProvider,
    DateTime Function()? clock,
  }) : endpoint = buildEndpoint(
         baseUrl: baseUrl,
         emulator: useEmulators,
         android:
             isAndroid ??
             (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       ),
       _clientFactory = clientFactory ?? (() => http.Client()),
       _tokenProvider =
           tokenProvider ??
           (() async {
             final user = FirebaseAuth.instance.currentUser;
             return await user?.getIdToken();
           }),
       _currentUidProvider =
           currentUidProvider ?? (() => FirebaseAuth.instance.currentUser?.uid),
       _projectIdProvider =
           projectIdProvider ?? (() => Firebase.app().options.projectId),
       _clock = clock ?? DateTime.now;

  static Uri buildEndpoint({
    required String baseUrl,
    required bool emulator,
    required bool android,
  }) {
    if (emulator) {
      return Uri.parse(
        android
            ? 'http://10.0.2.2:8000/ai/predict'
            : 'http://127.0.0.1:8000/ai/predict',
      );
    }

    // Use only trusted application configuration.
    final uri = Uri.tryParse(baseUrl);

    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment) {
      throw const AiPredictionException(
        'عنوان خادم الذكاء الاصطناعي غير صالح.',
      );
    }

    final path = uri.path.replaceAll(RegExp(r'/+$'), '');

    return uri.replace(path: '$path/ai/predict');
  }

  void _validateImage({
    required Uint8List imageBytes,
    required String mimeType,
  }) {
    if (imageBytes.isEmpty) {
      throw const AiPredictionException('يرجى التقاط صورة أولاً.');
    }

    if (imageBytes.length > maxImageBytes) {
      throw const AiPredictionException(
        'حجم الصورة يجب ألا يتجاوز 5 ميغابايت.',
      );
    }

    if (!allowedMimeTypes.contains(mimeType)) {
      throw const AiPredictionException(
        'صيغة الصورة غير مدعومة. استخدم JPG أو PNG أو WebP.',
      );
    }
  }

  void _validateProject() {
    final expectedProject = useEmulators ? 'demo-rasd' : 'rasd-5896e';

    if (_projectIdProvider() != expectedProject) {
      throw const AiPredictionException('إعدادات مشروع Firebase غير متوافقة.');
    }
  }

  Future<AiPredictionModel> predict({
    required Uint8List imageBytes,
    required String mimeType,
  }) async {
    _validateImage(imageBytes: imageBytes, mimeType: mimeType);

    _validateProject();

    final uid = _currentUidProvider();

    if (uid == null || uid.isEmpty) {
      throw const AiPredictionException(
        'يرجى تسجيل الدخول أولاً.',
        statusCode: 401,
      );
    }

    // Preserve the original image bytes during the request.
    final originalBytes = Uint8List.fromList(imageBytes);

    String? token;

    try {
      token = await _tokenProvider();
    } catch (_) {
      throw const AiPredictionException(
        'تعذر التحقق من جلسة تسجيل الدخول.',
        statusCode: 401,
      );
    }

    if (token == null || token.isEmpty || _currentUidProvider() != uid) {
      throw const AiPredictionException(
        'انتهت جلسة تسجيل الدخول.',
        statusCode: 401,
      );
    }

    final extension = switch (mimeType) {
      'image/jpeg' => 'jpg',
      'image/png' => 'png',
      'image/webp' => 'webp',
      _ => throw const AiPredictionException('صيغة الصورة غير مدعومة.'),
    };

    final request = http.MultipartRequest('POST', endpoint)
      ..followRedirects = false
      ..headers['Authorization'] = 'Bearer $token'
      ..files.add(
        http.MultipartFile.fromBytes(
          'image',
          originalBytes,
          filename: 'report.$extension',
          contentType: MediaType.parse(mimeType),
        ),
      );

    final client = _clientFactory();
    final startedAt = _clock();

    try {
      final response = await _send(client, request).timeout(requestTimeout);

      if (_currentUidProvider() != uid) {
        throw const AiPredictionException(
          'تغيرت جلسة المستخدم أثناء تحليل الصورة.',
          statusCode: 401,
        );
      }

      if (response.statusCode != 200) {
        throw _responseException(response);
      }

      final dynamic decoded = jsonDecode(utf8.decode(response.bodyBytes));

      if (decoded is! Map<String, dynamic>) {
        throw const AiPredictionException(
          'استجابة الذكاء الاصطناعي غير صالحة.',
        );
      }

      final result = AiPredictionModel.fromJson(
        decoded,
        requestStartedAt: startedAt,
      );

      if (result.isExpiredAt(_clock())) {
        throw const AiPredictionException('انتهت صلاحية نتيجة التحليل.');
      }

      return result;
    } on AiPredictionException {
      rethrow;
    } on TimeoutException {
      throw const AiPredictionException(
        'استغرق تحليل الصورة وقتاً طويلاً. '
        'يمكنك اختيار التصنيف يدوياً.',
      );
    } on http.ClientException {
      throw const AiPredictionException(
        'تعذر الاتصال بالخادم. تحقق من الإنترنت.',
      );
    } on FormatException {
      throw const AiPredictionException('استجابة الذكاء الاصطناعي غير صالحة.');
    } catch (_) {
      throw const AiPredictionException(
        'تعذر تحليل الصورة. يمكنك اختيار التصنيف يدوياً.',
      );
    } finally {
      client.close();
    }
  }

  Future<http.Response> _send(
    http.Client client,
    http.MultipartRequest request,
  ) async {
    final response = await client.send(request);

    return http.Response.fromStream(response);
  }

  AiPredictionException _responseException(http.Response response) {
    final status = response.statusCode;

    switch (status) {
      case 400:
        return const AiPredictionException(
          'الصورة غير صالحة للتحليل.',
          statusCode: 400,
        );

      case 401:
        return const AiPredictionException(
          'يرجى تسجيل الدخول مجدداً.',
          statusCode: 401,
        );

      case 403:
        return const AiPredictionException(
          'ليس لديك صلاحية لاستخدام هذه الخدمة.',
          statusCode: 403,
        );

      case 422:
        return const AiPredictionException(
          'تعذر قراءة بيانات الصورة.',
          statusCode: 422,
        );

      case 429:
        final value = int.tryParse(response.headers['retry-after'] ?? '');

        return AiPredictionException(
          'خدمة الذكاء الاصطناعي مشغولة حالياً. '
          'يمكنك المحاولة لاحقاً أو اختيار التصنيف يدوياً.',
          statusCode: 429,
          retryAfterSeconds: value != null && value >= 0 ? value : null,
        );

      case 502:
        return const AiPredictionException(
          'تعذر الحصول على نتيجة من الذكاء الاصطناعي.',
          statusCode: 502,
        );

      case 503:
        return const AiPredictionException(
          'خدمة الذكاء الاصطناعي غير متاحة حالياً.',
          statusCode: 503,
        );

      case 504:
        return const AiPredictionException(
          'انتهت مهلة تحليل الصورة.',
          statusCode: 504,
        );

      default:
        return AiPredictionException(
          'تعذر تحليل الصورة. يمكنك اختيار التصنيف يدوياً.',
          statusCode: status,
        );
    }
  }
}

import 'dart:typed_data';

import '../../models/ai_prediction_model.dart';
import 'ai_prediction_service.dart';

typedef SessionImagePredictor = Future<AiPredictionModel> Function({
  required Uint8List imageBytes,
  required String mimeType,
});

class AiPredictionSession {
  final String ownerId;
  final String mimeType;

  final SessionImagePredictor predictor;
  final String? Function() currentOwnerProvider;
  final DateTime Function() _clock;

  Uint8List? _imageBytes;

  AiPredictionModel? _prediction;
  Future<AiPredictionModel>? _pending;

  AiPredictionException? _failure;
  DateTime? _retryAvailableAt;

  bool _invalidated = false;

  AiPredictionSession({
    required Uint8List imageBytes,
    required this.mimeType,
    required this.ownerId,
    required this.predictor,
    required this.currentOwnerProvider,
    DateTime Function()? clock,
  }) : _imageBytes = Uint8List.fromList(imageBytes),
       _clock = clock ?? DateTime.now {
    if (ownerId.isEmpty || ownerId.trim() != ownerId) {
      throw ArgumentError('Invalid session owner.');
    }

    if (imageBytes.isEmpty || imageBytes.length > 5 * 1024 * 1024) {
      throw ArgumentError('Invalid image size.');
    }

    if (!const {'image/jpeg', 'image/png', 'image/webp'}.contains(mimeType)) {
      throw ArgumentError('Unsupported image format.');
    }
  }

  bool get isInvalidated {
    if (!_invalidated && currentOwnerProvider() != ownerId) {
      invalidate();
    }

    return _invalidated;
  }

  bool matchesImage(Uint8List bytes, String type) {
    if (isInvalidated || type != mimeType) return false;
    final stored = _imageBytes;
    if (stored == null || stored.length != bytes.length) return false;
    for (var index = 0; index < bytes.length; index++) {
      if (stored[index] != bytes[index]) return false;
    }
    return true;
  }

  bool get isAnalyzing {
    return !isInvalidated && _pending != null;
  }

  AiPredictionModel? get currentPrediction {
    if (isInvalidated) return null;

    final prediction = _prediction;

    if (prediction == null) return null;

    if (prediction.isExpiredAt(_clock())) {
      _prediction = null;

      _failure = const AiPredictionException(
        'انتهت صلاحية نتيجة التحليل. '
        'يمكنك إعادة التحليل أو اختيار التصنيف يدوياً.',
      );

      return null;
    }

    return prediction;
  }

  String? get predictionId {
    return currentPrediction?.predictionId;
  }

  bool get hasValidPrediction {
    return currentPrediction != null;
  }

  int get retryAfterSeconds {
    if (isInvalidated) return 0;

    final availableAt = _retryAvailableAt;

    if (availableAt == null) return 0;

    final remaining = availableAt.difference(_clock());

    if (remaining.inMicroseconds <= 0) {
      return 0;
    }

    return (remaining.inMicroseconds / Duration.microsecondsPerSecond).ceil();
  }

  bool get canRetry {
    return !isInvalidated && _pending == null && retryAfterSeconds == 0;
  }

  void _ensureActive() {
    if (isInvalidated) {
      throw const AiPredictionException(
        'لم تعد جلسة التحليل صالحة. '
        'يرجى اختيار الصورة مرة أخرى.',
      );
    }
  }

  // Invalidate the session when the image or account changes,
  // or when the reporting flow is closed.
  void invalidate() {
    _invalidated = true;

    _imageBytes = null;
    _prediction = null;
    _pending = null;
    _failure = null;
    _retryAvailableAt = null;
  }

  // A rejected or expired reference may not be used on the next submission.
  // The user must explicitly retry analysis or confirm a manual category.
  void discardPrediction() {
    if (isInvalidated || _pending != null) return;
    _prediction = null;
    _failure = const AiPredictionException('نتيجة التحليل غير متاحة.');
  }

  AiPredictionException _storedFailure() {
    final failure = _failure!;

    return AiPredictionException(
      failure.message,
      statusCode: failure.statusCode,
      retryAfterSeconds: retryAfterSeconds,
    );
  }

  Future<AiPredictionModel> analyze({bool retry = false}) async {
    _ensureActive();

    // Reuse the current valid prediction.
    final cached = currentPrediction;

    if (cached != null) {
      return cached;
    }

    // Reuse an existing pending request.
    final pending = _pending;

    if (pending != null) {
      final result = await pending;

      _ensureActive();

      if (result.isExpiredAt(_clock())) {
        throw const AiPredictionException('انتهت صلاحية نتيجة التحليل.');
      }

      return result;
    }

    // Respect server rate limits.
    if (retryAfterSeconds > 0 && _failure != null) {
      throw _storedFailure();
    }

    // Failed or expired requests require an explicit retry.
    if (_failure != null && !retry) {
      throw _storedFailure();
    }

    _failure = null;
    _retryAvailableAt = null;

    final request = _performPrediction();

    _pending = request;

    try {
      final result = await request;

      _ensureActive();

      if (result.isExpiredAt(_clock())) {
        throw const AiPredictionException('انتهت صلاحية نتيجة التحليل.');
      }

      return result;
    } finally {
      if (identical(_pending, request)) {
        _pending = null;
      }
    }
  }

  Future<AiPredictionModel> _performPrediction() async {
    try {
      _ensureActive();

      final bytes = _imageBytes!;

      // Send a separate copy to preserve the original image.
      final result = await predictor(
        imageBytes: Uint8List.fromList(bytes),
        mimeType: mimeType,
      );

      // Reject responses from invalidated sessions.
      _ensureActive();

      if (result.isExpiredAt(_clock())) {
        throw const AiPredictionException('انتهت صلاحية نتيجة التحليل.');
      }

      _prediction = result;
      _failure = null;
      _retryAvailableAt = null;

      return result;
    } on AiPredictionException catch (error) {
      _ensureActive();

      _prediction = null;
      _failure = error;

      final retryAfter = error.retryAfterSeconds;

      if (retryAfter != null && retryAfter > 0) {
        _retryAvailableAt = _clock().add(Duration(seconds: retryAfter));
      }

      rethrow;
    } catch (_) {
      _ensureActive();

      _prediction = null;

      const failure = AiPredictionException(
        'تعذر تحليل الصورة. '
        'يمكنك اختيار التصنيف يدوياً.',
      );

      _failure = failure;

      throw failure;
    }
  }
}

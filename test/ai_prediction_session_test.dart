import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/core/services/ai_prediction_service.dart';
import 'package:city_issue_reporter/core/services/ai_prediction_session.dart';
import 'package:city_issue_reporter/models/ai_prediction_model.dart';

void main() {
  late DateTime now;
  late String? owner;
  late int calls;

  setUp(() {
    now = DateTime.utc(2026, 12, 22, 12);
    owner = 'citizen-1';
    calls = 0;
  });

  AiPredictionModel prediction({
    String id = 'prediction-1',
    int expiresIn = 600,
    DateTime? startedAt,
  }) {
    return AiPredictionModel.fromJson({
      'success': true,
      'aiPredictedCategory': 'pothole',
      'aiConfidence': 0.95,
      'severity': 'high',
      'suggestedPriority': 'high',
      'requiresManualSelection': false,
      'predictionId': id,
      'predictionExpiresIn': expiresIn,
    }, requestStartedAt: startedAt ?? now);
  }

  Future<AiPredictionModel> defaultPredictor({
    required Uint8List imageBytes,
    required String mimeType,
  }) async {
    calls++;

    return prediction(id: 'prediction-$calls');
  }

  AiPredictionSession makeSession({
    SessionImagePredictor? predictor,
    Uint8List? bytes,
    String mimeType = 'image/png',
    String ownerId = 'citizen-1',
  }) {
    return AiPredictionSession(
      imageBytes: bytes ?? Uint8List.fromList([1, 2, 3, 4]),
      mimeType: mimeType,
      ownerId: ownerId,
      predictor: predictor ?? defaultPredictor,
      currentOwnerProvider: () => owner,
      clock: () => now,
    );
  }

  final predictionException = isA<AiPredictionException>();

  group('Prediction session initialization', () {
    test('Initial session has no prediction', () {
      final session = makeSession();

      expect(session.currentPrediction, isNull);
      expect(session.predictionId, isNull);
      expect(session.hasValidPrediction, isFalse);
      expect(session.isAnalyzing, isFalse);
      expect(session.isInvalidated, isFalse);
      expect(calls, 0);
    });

    test('Empty owner is rejected', () {
      expect(() => makeSession(ownerId: ''), throwsArgumentError);
    });

    test('Malformed owner is rejected', () {
      expect(() => makeSession(ownerId: ' citizen-1 '), throwsArgumentError);
    });

    test('Empty image is rejected', () {
      expect(() => makeSession(bytes: Uint8List(0)), throwsArgumentError);
    });

    test('Oversized image is rejected', () {
      expect(
        () => makeSession(bytes: Uint8List(5 * 1024 * 1024 + 1)),
        throwsArgumentError,
      );
    });

    test('Unsupported MIME type is rejected', () {
      expect(() => makeSession(mimeType: 'image/gif'), throwsArgumentError);
    });
  });

  group('Integration receipt safety', () {
    test('Only the original bytes and MIME can match a session', () {
      final session = makeSession();
      expect(session.matchesImage(Uint8List.fromList([1, 2, 3, 4]), 'image/png'), isTrue);
      expect(session.matchesImage(Uint8List.fromList([1, 2, 3, 5]), 'image/png'), isFalse);
      expect(session.matchesImage(Uint8List.fromList([1, 2, 3, 4]), 'image/jpeg'), isFalse);
      owner = 'citizen-2';
      expect(session.matchesImage(Uint8List.fromList([1, 2, 3, 4]), 'image/png'), isFalse);
    });

    test('Rejected receipt requires a deliberate retry', () async {
      final session = makeSession();
      await session.analyze();
      session.discardPrediction();
      expect(session.predictionId, isNull);
      await expectLater(session.analyze(), throwsA(predictionException));
      expect(calls, 1);
      final fresh = await session.analyze(retry: true);
      expect(fresh.predictionId, 'prediction-2');
      expect(calls, 2);
    });
  });

  group('Prediction caching', () {
    test('Successful analysis stores prediction ID', () async {
      final session = makeSession();

      final result = await session.analyze();

      expect(calls, 1);
      expect(session.currentPrediction, same(result));
      expect(session.predictionId, 'prediction-1');
      expect(session.hasValidPrediction, isTrue);
      expect(session.isAnalyzing, isFalse);
    });

    test('Repeated analysis reuses valid result', () async {
      final session = makeSession();

      final first = await session.analyze();
      final second = await session.analyze();

      expect(first, same(second));
      expect(calls, 1);
    });

    test('Retry does not replace a valid prediction', () async {
      final session = makeSession();

      final first = await session.analyze();
      final second = await session.analyze(retry: true);

      expect(first, same(second));
      expect(calls, 1);
    });

    test('Concurrent requests share pending prediction', () async {
      final completer = Completer<AiPredictionModel>();

      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) {
          calls++;
          return completer.future;
        },
      );

      final first = session.analyze();
      final second = session.analyze();

      expect(calls, 1);
      expect(session.isAnalyzing, isTrue);
      expect(session.canRetry, isFalse);

      final result = prediction();

      completer.complete(result);

      expect(await first, same(result));
      expect(await second, same(result));

      expect(calls, 1);
      expect(session.isAnalyzing, isFalse);
    });

    test('Original image is preserved after input mutation', () async {
      final bytes = Uint8List.fromList([1, 2, 3, 4]);

      final session = makeSession(
        bytes: bytes,
        predictor: ({required imageBytes, required mimeType}) async {
          expect(imageBytes, orderedEquals([1, 2, 3, 4]));
          expect(mimeType, 'image/png');

          return prediction();
        },
      );

      bytes[0] = 99;

      await session.analyze();
    });

    test('Predictor cannot modify stored image bytes', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          expect(imageBytes, orderedEquals([1, 2, 3, 4]));

          imageBytes[0] = 99;

          if (calls == 1) {
            throw const AiPredictionException('Network error');
          }

          return prediction();
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      await session.analyze(retry: true);

      expect(calls, 2);
      expect(session.hasValidPrediction, isTrue);
    });
  });

  group('Prediction expiration', () {
    test('Prediction remains valid before expiration', () async {
      final session = makeSession();

      await session.analyze();

      now = now.add(const Duration(seconds: 599));

      expect(session.hasValidPrediction, isTrue);
      expect(session.predictionId, 'prediction-1');
    });

    test('Prediction expires exactly at deadline', () async {
      final session = makeSession();

      await session.analyze();

      now = now.add(const Duration(seconds: 600));

      expect(session.currentPrediction, isNull);
      expect(session.predictionId, isNull);
      expect(session.hasValidPrediction, isFalse);
    });

    test('Expired prediction does not restart automatically', () async {
      final session = makeSession();

      await session.analyze();

      now = now.add(const Duration(seconds: 601));

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(calls, 1);
      expect(session.predictionId, isNull);
    });

    test('Explicit retry replaces expired prediction', () async {
      final session = makeSession();

      final first = await session.analyze();

      now = now.add(const Duration(seconds: 601));

      final second = await session.analyze(retry: true);

      expect(calls, 2);
      expect(second.predictionId, isNot(first.predictionId));
      expect(session.predictionId, 'prediction-2');
    });

    test('Already expired API response is rejected', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          return prediction(
            startedAt: now.subtract(const Duration(seconds: 601)),
          );
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(session.currentPrediction, isNull);
      expect(session.predictionId, isNull);
    });
  });

  group('Session ownership and invalidation', () {
    test('Invalidation removes cached prediction', () async {
      final session = makeSession();

      await session.analyze();

      session.invalidate();

      expect(session.isInvalidated, isTrue);
      expect(session.predictionId, isNull);
      expect(session.currentPrediction, isNull);
      expect(session.canRetry, isFalse);
    });

    test('Invalidated session cannot analyze again', () async {
      final session = makeSession();

      session.invalidate();

      await expectLater(
        session.analyze(retry: true),
        throwsA(predictionException),
      );

      expect(calls, 0);
    });

    test('Changing account removes existing prediction', () async {
      final session = makeSession();

      await session.analyze();

      owner = 'citizen-2';

      expect(session.predictionId, isNull);
      expect(session.isInvalidated, isTrue);
      expect(session.hasValidPrediction, isFalse);
    });

    test('Signing out removes existing prediction', () async {
      final session = makeSession();

      await session.analyze();

      owner = null;

      expect(session.predictionId, isNull);
      expect(session.isInvalidated, isTrue);
    });

    test('Returning to old account does not revive session', () async {
      final session = makeSession();

      await session.analyze();

      owner = null;

      expect(session.isInvalidated, isTrue);

      owner = 'citizen-1';

      expect(session.isInvalidated, isTrue);
      expect(session.predictionId, isNull);
    });

    test('Wrong owner cannot start analysis', () async {
      owner = 'citizen-2';

      final session = makeSession();

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(calls, 0);
    });

    test('Invalidation rejects late prediction', () async {
      final completer = Completer<AiPredictionModel>();

      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) {
          return completer.future;
        },
      );

      final pending = session.analyze();

      final check = expectLater(pending, throwsA(predictionException));

      session.invalidate();

      completer.complete(prediction());

      await check;

      expect(session.predictionId, isNull);
      expect(session.isInvalidated, isTrue);
    });

    test('Account change rejects pending response', () async {
      final completer = Completer<AiPredictionModel>();

      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) {
          return completer.future;
        },
      );

      final pending = session.analyze();

      final check = expectLater(pending, throwsA(predictionException));

      owner = 'citizen-2';

      completer.complete(prediction());

      await check;

      expect(session.currentPrediction, isNull);
      expect(session.isInvalidated, isTrue);
    });

    test('New image session remains independent', () async {
      final completer = Completer<AiPredictionModel>();

      final oldSession = makeSession(
        predictor: ({required imageBytes, required mimeType}) {
          return completer.future;
        },
      );

      final pending = oldSession.analyze();

      final oldCheck = expectLater(pending, throwsA(predictionException));

      oldSession.invalidate();

      final newSession = makeSession(
        bytes: Uint8List.fromList([5, 6, 7, 8]),
        predictor: ({required imageBytes, required mimeType}) async {
          expect(imageBytes, orderedEquals([5, 6, 7, 8]));

          return prediction(id: 'new-image-prediction');
        },
      );

      await newSession.analyze();

      completer.complete(prediction(id: 'old-image-prediction'));

      await oldCheck;

      expect(oldSession.predictionId, isNull);
      expect(newSession.predictionId, 'new-image-prediction');
    });
  });

  group('Error handling and retry', () {
    test('Failed request does not repeat automatically', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          throw const AiPredictionException('Network failure');
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(calls, 1);
      expect(session.predictionId, isNull);
      expect(session.canRetry, isTrue);
    });

    test('Manual retry succeeds after network failure', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          if (calls == 1) {
            throw const AiPredictionException('Network failure');
          }

          return prediction(id: 'retry-success');
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      final result = await session.analyze(retry: true);

      expect(calls, 2);
      expect(result.predictionId, 'retry-success');
      expect(session.hasValidPrediction, isTrue);
    });

    test('Unexpected exceptions become safe API errors', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          throw StateError('Unexpected internal error');
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(session.currentPrediction, isNull);
      expect(session.isAnalyzing, isFalse);
    });

    test('Rate limit blocks retry before deadline', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          throw const AiPredictionException(
            'Rate limited',
            statusCode: 429,
            retryAfterSeconds: 30,
          );
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(session.retryAfterSeconds, 30);
      expect(session.canRetry, isFalse);

      now = now.add(const Duration(seconds: 10));

      expect(session.retryAfterSeconds, 20);

      await expectLater(
        session.analyze(retry: true),
        throwsA(
          isA<AiPredictionException>()
              .having((error) => error.statusCode, 'statusCode', 429)
              .having(
                (error) => error.retryAfterSeconds,
                'retryAfterSeconds',
                20,
              ),
        ),
      );

      expect(calls, 1);
    });

    test('Retry becomes available at cooldown deadline', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          if (calls == 1) {
            throw const AiPredictionException(
              'Rate limited',
              statusCode: 429,
              retryAfterSeconds: 30,
            );
          }

          return prediction();
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      now = now.add(const Duration(seconds: 30));

      expect(session.retryAfterSeconds, 0);
      expect(session.canRetry, isTrue);

      await session.analyze(retry: true);

      expect(calls, 2);
      expect(session.hasValidPrediction, isTrue);
    });

    test('Cooldown rounds remaining time upward', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          throw const AiPredictionException(
            'Rate limited',
            statusCode: 429,
            retryAfterSeconds: 30,
          );
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      now = now.add(const Duration(seconds: 29, milliseconds: 500));

      expect(session.retryAfterSeconds, 1);
      expect(session.canRetry, isFalse);
    });

    test('Cooldown completion does not trigger automatic retry', () async {
      final session = makeSession(
        predictor: ({required imageBytes, required mimeType}) async {
          calls++;

          throw const AiPredictionException(
            'Rate limited',
            statusCode: 429,
            retryAfterSeconds: 10,
          );
        },
      );

      await expectLater(session.analyze(), throwsA(predictionException));

      now = now.add(const Duration(seconds: 11));

      await expectLater(session.analyze(), throwsA(predictionException));

      expect(calls, 1);
      expect(session.canRetry, isTrue);
    });
  });
}

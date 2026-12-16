import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../../core/services/correction_request_api_service.dart';
import 'correction_evidence_panel.dart';

class CorrectionRemoteEvidence extends StatefulWidget {
  final String reportId;
  final String requestId;
  final bool hasImage;

  final CorrectionRequestApiService? api;
  final bool enabled;

  final ImageProvider<Object>? localImage;

  // Injectable session sources for widget tests.
  final Stream<String?>? sessionChanges;
  final String? Function()? currentSession;

  const CorrectionRemoteEvidence({
    super.key,
    required this.reportId,
    required this.requestId,
    required this.hasImage,
    this.api,
    this.enabled = correctionApiEnabled,
    this.localImage,
    this.sessionChanges,
    this.currentSession,
  }) : assert((sessionChanges == null) == (currentSession == null));

  @override
  State<CorrectionRemoteEvidence> createState() =>
      _CorrectionRemoteEvidenceState();
}

class _CorrectionRemoteEvidenceState extends State<CorrectionRemoteEvidence> {
  late CorrectionRequestApiService _api;

  CorrectionImageResult? _result;

  ImageProvider<Object>? _provider;

  StreamSubscription<String?>? _sessionSubscription;

  Timer? _expirationTimer;

  ValueNotifier<bool> _imageAccess = ValueNotifier<bool>(false);

  String? _sessionUid;

  bool _sessionInvalidated = false;

  bool _loading = false;

  String? _error;

  int _generation = 0;

  bool get _requiresRemoteAccess =>
      widget.localImage == null && widget.hasImage && widget.enabled;

  String? _currentUid() {
    if (widget.currentSession != null) {
      return widget.currentSession!();
    }

    return FirebaseAuth.instance.currentUser?.uid;
  }

  @override
  void initState() {
    super.initState();

    _api = widget.api ?? CorrectionRequestApiService();

    _configureSession();

    _loadImage();
  }

  void _configureSession() {
    if (!_requiresRemoteAccess ||
        _sessionSubscription != null ||
        _sessionInvalidated) {
      return;
    }

    try {
      _sessionUid = _currentUid();

      if (_sessionUid == null) {
        _sessionInvalidated = true;
        return;
      }

      final changes =
          widget.sessionChanges ??
          FirebaseAuth.instance.authStateChanges().map((user) => user?.uid);

      _sessionSubscription = changes.listen(
        (uid) {
          if (uid != _sessionUid) {
            _invalidateSession();
          }
        },
        onError: (Object error) {
          _invalidateSession();
        },
      );
    } catch (_) {
      _sessionInvalidated = true;
    }
  }

  bool _sessionIsValid() {
    if (_sessionInvalidated || _sessionUid == null) {
      return false;
    }

    try {
      return _currentUid() == _sessionUid;
    } catch (_) {
      return false;
    }
  }

  void _invalidateSession() {
    if (!mounted || _sessionInvalidated) return;

    _sessionInvalidated = true;

    _generation++;

    _clearProvider();

    setState(() {
      _loading = false;
      _error = 'تغيرت جلسة تسجيل الدخول. افتح الطلب مجدداً.';
    });
  }

  @override
  void didUpdateWidget(covariant CorrectionRemoteEvidence oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.api != widget.api) {
      _api = widget.api ?? CorrectionRequestApiService();
    }

    if (oldWidget.reportId != widget.reportId ||
        oldWidget.requestId != widget.requestId ||
        oldWidget.hasImage != widget.hasImage ||
        oldWidget.enabled != widget.enabled ||
        oldWidget.localImage != widget.localImage ||
        oldWidget.api != widget.api) {
      _configureSession();

      _loadImage();
    }
  }

  void _clearProvider() {
    _expirationTimer?.cancel();

    _expirationTimer = null;

    // Invalidate both the preview and the expanded image.
    _imageAccess.value = false;

    final previous = _provider;

    _provider = null;

    _result = null;

    if (previous != null) {
      unawaited(previous.evict());
    }
  }

  void _expireImage(int generation) {
    if (!mounted || generation != _generation) {
      return;
    }

    _generation++;

    _clearProvider();

    setState(() {
      _loading = false;
      _error = 'انتهت صلاحية رابط الصورة. أعد تحميلها.';
    });
  }

  void _scheduleExpiration(CorrectionImageResult result, int generation) {
    _expirationTimer?.cancel();

    final remaining = result.expiresAt.difference(DateTime.now());

    if (remaining <= Duration.zero) {
      _expireImage(generation);
      return;
    }

    _expirationTimer = Timer(remaining, () => _expireImage(generation));
  }

  Future<void> _loadImage() async {
    final generation = ++_generation;

    _clearProvider();

    if (!_requiresRemoteAccess) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }

      return;
    }

    if (!_sessionIsValid()) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'تغيرت جلسة تسجيل الدخول. افتح الطلب مجدداً.';
        });
      }

      return;
    }

    final reportId = widget.reportId;
    final requestId = widget.requestId;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final result = await _api.getCorrectionImage(
        reportId: reportId,
        requestId: requestId,
      );

      if (!mounted || generation != _generation) {
        return;
      }

      if (!_sessionIsValid()) {
        _invalidateSession();
        return;
      }

      if (result.isExpired) {
        throw const CorrectionApiException(
          'انتهت صلاحية رابط الصورة. حاول مجدداً.',
        );
      }

      setState(() {
        _result = result;

        _provider = NetworkImage(result.imageUrl.toString());

        _imageAccess = ValueNotifier<bool>(true);

        _loading = false;
        _error = null;
      });

      _scheduleExpiration(result, generation);
    } on CorrectionApiException catch (error) {
      if (!mounted || generation != _generation) {
        return;
      }

      setState(() {
        _loading = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted || generation != _generation) {
        return;
      }

      setState(() {
        _loading = false;
        _error = 'تعذر استرجاع الصورة المرفقة.';
      });
    }
  }

  @override
  void dispose() {
    _generation++;

    _sessionSubscription?.cancel();

    _clearProvider();

    super.dispose();
  }

  Widget _stateCard({required Widget child}) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Card(
        margin: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'الصورة التوضيحية المرفقة',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),

              const Divider(),

              const SizedBox(height: 12),

              child,
            ],
          ),
        ),
      ),
    );
  }

  Widget _loadingState() {
    return _stateCard(
      child: const Padding(
        padding: EdgeInsets.all(24),
        child: Column(
          key: Key('remote_evidence_loading'),
          children: [
            CircularProgressIndicator(),

            SizedBox(height: 16),

            Text('جاري استرجاع الصورة المرفقة...', textAlign: TextAlign.center),
          ],
        ),
      ),
    );
  }

  Widget _errorState(String message) {
    return _stateCard(
      child: Column(
        key: const Key('remote_evidence_error'),
        children: [
          const Icon(Icons.broken_image_outlined, size: 44, color: Colors.grey),

          const SizedBox(height: 12),

          Text(message, textAlign: TextAlign.center),

          if (!_sessionInvalidated) ...[
            const SizedBox(height: 12),

            OutlinedButton.icon(
              key: const Key('remote_evidence_retry'),
              onPressed: _loading ? null : _loadImage,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة تحميل الصورة'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _disabledState() {
    return _stateCard(
      child: const Column(
        key: Key('remote_evidence_disabled'),
        children: [
          Icon(Icons.lock_outline, size: 40, color: Colors.grey),

          SizedBox(height: 12),

          Text(
            'توجد صورة مرفقة، لكن خدمة عرض الصور غير مفعلة حالياً.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.localImage != null) {
      return CorrectionEvidencePanel(image: widget.localImage);
    }

    if (!widget.hasImage) {
      return const CorrectionEvidencePanel();
    }

    if (!widget.enabled) {
      return _disabledState();
    }

    if (_sessionInvalidated) {
      return _errorState('تغيرت جلسة تسجيل الدخول. افتح الطلب مجدداً.');
    }

    if (_loading) {
      return _loadingState();
    }

    if (_error != null) {
      return _errorState(_error!);
    }

    final provider = _provider;
    final result = _result;

    if (provider == null || result == null) {
      return _errorState('تعذر استرجاع الصورة المرفقة.');
    }

    if (result.isExpired) {
      return _errorState('انتهت صلاحية رابط الصورة. أعد تحميلها.');
    }

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CorrectionEvidencePanel(image: provider, imageAccess: _imageAccess),

          OutlinedButton.icon(
            key: const Key('remote_evidence_refresh'),
            onPressed: _loading ? null : _loadImage,
            icon: const Icon(Icons.refresh),
            label: const Text('تحديث رابط الصورة'),
          ),

          const SizedBox(height: 16),
        ],
      ),
    );
  }
}

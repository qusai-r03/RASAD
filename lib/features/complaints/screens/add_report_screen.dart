import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/config/city_runtime.dart';
import '../../../core/services/ai_prediction_service.dart';
import '../../../core/services/ai_prediction_session.dart';
import 'category_confirmation_screen.dart';

typedef ReportPhotoPicker = Future<XFile?> Function(ImageSource source);

class AddReportScreen extends StatefulWidget {
  final ReportPhotoPicker? photoPicker;
  final AiImagePredictor? predictor;
  final ValueChanged<String>? onPreviewConfirmed;

  const AddReportScreen({super.key})
    : photoPicker = null,
      predictor = null,
      onPreviewConfirmed = null;

  const AddReportScreen.preview({
    super.key,
    required ReportPhotoPicker this.photoPicker,
    required AiImagePredictor this.predictor,
    required ValueChanged<String> this.onPreviewConfirmed,
  });

  bool get isPreview => predictor != null;

  @override
  State<AddReportScreen> createState() => _AddReportScreenState();
}

class _AddReportScreenState extends State<AddReportScreen> {
  static const Color primaryBlue = Color(0xFF123B5D);
  static const Color buttonBlue = Color(0xFF0057C8);

  static const int maxImageBytes = 5 * 1024 * 1024;

  // Isolated preview identity, not a real Firebase UID.
  static const String _previewOwnerId = 'isolated-preview';

  final TextEditingController descriptionController = TextEditingController();

  final ImagePicker _picker = ImagePicker();

  XFile? selectedImage;
  Uint8List? previewBytes;

  AiPredictionSession? _predictionSession;

  bool isTakingPhoto = false;
  bool _navigating = false;

  bool get _busy => isTakingPhoto || _navigating;

  void _invalidatePredictionSession() {
    _predictionSession?.invalidate();
    _predictionSession = null;
  }

  AiPredictionSession? _getPredictionSession(Uint8List imageBytes) {
    if (!widget.isPreview && !CityRuntime.aiPredictionEnabled) return null;

    final existing = _predictionSession;

    if (existing != null && !existing.isInvalidated) {
      return existing;
    }

    final owner = widget.isPreview
        ? _previewOwnerId
        : FirebaseAuth.instance.currentUser?.uid;
    if (owner == null || owner.isEmpty) return null;

    final predictor = widget.predictor ??
        ({required Uint8List imageBytes, required String mimeType}) =>
            AiPredictionService(
              baseUrl: CityRuntime.apiBaseUrl,
              useEmulators: CityRuntime.useEmulators,
            ).predict(imageBytes: imageBytes, mimeType: mimeType);

    final mimeType = detectAiImageMimeType(imageBytes);

    if (mimeType == null) return null;

    final session = AiPredictionSession(
      imageBytes: imageBytes,
      mimeType: mimeType,
      ownerId: owner,
      predictor: predictor,
      currentOwnerProvider: () => widget.isPreview
          ? _previewOwnerId
          : FirebaseAuth.instance.currentUser?.uid,
    );

    _predictionSession = session;

    return session;
  }

  @override
  void didUpdateWidget(covariant AddReportScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.predictor != widget.predictor) {
      _invalidatePredictionSession();
    }
  }

  @override
  void dispose() {
    _invalidatePredictionSession();
    descriptionController.dispose();

    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _takePhoto([ImageSource source = ImageSource.camera]) async {
    if (_busy) return;

    setState(() {
      isTakingPhoto = true;
    });

    try {
      final picker = widget.photoPicker;

      final XFile? photo = picker != null
          ? await picker(source)
          : await _picker.pickImage(
              source: source,
              imageQuality: 85,
              maxWidth: 1600,
            );

      if (!mounted) return;

      // Cancelling the camera preserves the existing session.
      if (photo == null) return;

      final length = await photo.length();

      if (!mounted) return;

      if (length <= 0 || length > maxImageBytes) {
        _showMessage('الصورة غير صالحة أو يتجاوز حجمها 5 ميغابايت.');

        return;
      }

      final bytes = await photo.readAsBytes();

      if (!mounted) return;

      if (bytes.isEmpty || bytes.length > maxImageBytes) {
        _showMessage('تعذر قراءة الصورة أو أن حجمها غير صالح.');

        return;
      }

      // Invalidate only when a valid replacement is selected.
      _invalidatePredictionSession();

      setState(() {
        selectedImage = photo;
        previewBytes = Uint8List.fromList(bytes);
      });

      _showMessage('تم اختيار الصورة بنجاح');
    } catch (_) {
      if (!mounted) return;

      _showMessage(
        'تعذر فتح الكاميرا أو اختيار الصورة. '
        'حاولي مرة أخرى.',
      );
    } finally {
      if (mounted) {
        setState(() {
          isTakingPhoto = false;
        });
      }
    }
  }

  Future<void> _nextStep({bool analyze = true}) async {
    if (_busy) return;
    if (_predictionSession?.isInvalidated == true) {
      _invalidatePredictionSession();
      setState(() {
        selectedImage = null;
        previewBytes = null;
      });
      _showMessage('تغيرت جلسة المستخدم. يرجى اختيار الصورة من جديد.');
      return;
    }

    final image = selectedImage;
    final bytes = previewBytes;

    if (image == null || bytes == null || bytes.isEmpty) {
      _showMessage('يرجى التقاط صورة قبل المتابعة');

      return;
    }

    final description = descriptionController.text.trim();

    final originalBytes = Uint8List.fromList(bytes);

    setState(() {
      _navigating = true;
    });

    try {
      final Widget nextScreen;

      if (widget.isPreview) {
        final session = _getPredictionSession(originalBytes);

        nextScreen = CategoryConfirmationScreen.preview(
          image: image,
          previewBytes: originalBytes,
          description: description,
          predictor: widget.predictor!,
          onPreviewConfirmed: widget.onPreviewConfirmed!,
          predictionSession: session,
        );
      } else {
        final session = analyze ? _getPredictionSession(originalBytes) : null;
        nextScreen = CategoryConfirmationScreen(
          image: image,
          previewBytes: originalBytes,
          description: description,
          predictionSession: session,
        );
      }

      await Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => nextScreen),
      );
    } finally {
      if (mounted) {
        setState(() {
          _navigating = false;
        });
      }
    }
  }

  Widget _buildImagePreview() {
    return Container(
      // Allow the empty preview to grow with larger text.
      constraints: const BoxConstraints(minHeight: 250),
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFD6DFE8), width: 2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 12,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: previewBytes == null
          ? const Padding(
              padding: EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.camera_alt_outlined, size: 75, color: primaryBlue),
                  SizedBox(height: 15),
                  Text(
                    'لم يتم التقاط صورة بعد',
                    key: Key('report-image-empty'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, color: Colors.grey),
                  ),
                  SizedBox(height: 8),
                  Text(
                    'اضغطي على زر الكاميرا لالتقاط صورة',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                ],
              ),
            )
          : Image.memory(
              previewBytes!,
              key: const Key('report-image-preview'),
              width: double.infinity,
              height: 250,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return const SizedBox(
                  height: 250,
                  child: Center(child: Text('تعذر عرض الصورة')),
                );
              },
            ),
    );
  }

  Widget _buildCameraButton() {
    return ConstrainedBox(
      // Minimum height instead of a fixed height.
      constraints: const BoxConstraints(minHeight: 55),
      child: ElevatedButton.icon(
        key: const Key('report-camera-button'),
        onPressed: _busy ? null : _takePhoto,
        icon: isTakingPhoto
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.camera_alt),
        label: Text(
          isTakingPhoto
              ? 'جاري اختيار الصورة...'
              : selectedImage == null
              ? 'التقاط صورة'
              : 'إعادة التقاط الصورة',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
      ),
    );
  }

  Widget _buildDescription() {
    return TextField(
      key: const Key('report-description'),
      controller: descriptionController,
      maxLines: 4,
      maxLength: 500,
      decoration: InputDecoration(
        hintText: 'اكتبي تفاصيل إضافية عن المشكلة...',
        hintStyle: const TextStyle(color: Colors.grey),
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.all(16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: Color(0xFFD6DFE8)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: buttonBlue, width: 2),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: const Text('إضافة بلاغ جديد'),
          centerTitle: true,
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'تصوير المشكلة',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: primaryBlue,
                      ),
                    ),

                    const SizedBox(height: 10),

                    const Text(
                      'التقطي صورة واضحة للمشكلة '
                      'التي تريدين الإبلاغ عنها.',
                      style: TextStyle(fontSize: 15, color: Colors.grey),
                    ),

                    if (!widget.isPreview && CityRuntime.aiPredictionEnabled) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'عند المتابعة تُرسل الصورة إلى خادم راصد لتحليلها عبر Gemini. '
                        'تجنب تصوير الأشخاص أو المعلومات الشخصية.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ],
                    if (widget.isPreview) ...[
                      const SizedBox(height: 10),
                      const Text(
                        'وضع اختبار معزول دون إرسال بلاغ.',
                        style: TextStyle(
                          color: buttonBlue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],

                    const SizedBox(height: 24),

                    _buildImagePreview(),

                    const SizedBox(height: 22),

                    _buildCameraButton(),

                    const SizedBox(height: 12),

                    OutlinedButton.icon(
                      key: const Key('report-gallery-button'),
                      onPressed: _busy
                          ? null
                          : () => _takePhoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text(
                        'اختيار صورة من الجهاز',
                        textAlign: TextAlign.center,
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          vertical: 12,
                          horizontal: 16,
                        ),
                      ),
                    ),

                    const SizedBox(height: 35),

                    const Text(
                      'وصف المشكلة (اختياري)',
                      style: TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                        color: primaryBlue,
                      ),
                    ),

                    const SizedBox(height: 12),

                    _buildDescription(),

                    const SizedBox(height: 30),

                    ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 55),
                      child: ElevatedButton(
                        key: const Key('report-next-button'),
                        onPressed: _busy ? null : _nextStep,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: buttonBlue,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 16,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        child: Text(
                          !widget.isPreview && CityRuntime.aiPredictionEnabled
                              ? 'التالي — تحليل الصورة'
                              : 'التالي',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),

                    if (!widget.isPreview && CityRuntime.aiPredictionEnabled)
                      TextButton(
                        onPressed: _busy ? null : () => _nextStep(analyze: false),
                        child: const Text('متابعة بدون تحليل AI'),
                      ),
                    const SizedBox(height: 15),

                    const Text(
                      'سيتم تحديد موقع البلاغ تلقائياً '
                      'باستخدام GPS في خطوة التأكيد.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: Colors.grey),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

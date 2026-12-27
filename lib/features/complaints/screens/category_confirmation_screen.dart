import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

import 'package:image_picker/image_picker.dart';

import '../../../core/services/ai_prediction_service.dart';
import '../../../core/services/ai_prediction_session.dart';
import '../../../models/ai_prediction_model.dart';
import '../../../models/report_categories.dart';
import 'location_confirmation_screen.dart';

typedef AiImagePredictor = Future<AiPredictionModel> Function({
  required Uint8List imageBytes,
  required String mimeType,
});

String? detectAiImageMimeType(Uint8List bytes) {
  if (bytes.length >= 3 &&
      bytes[0] == 0xFF &&
      bytes[1] == 0xD8 &&
      bytes[2] == 0xFF) {
    return 'image/jpeg';
  }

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

  if (bytes.length >= 12 &&
      String.fromCharCodes(bytes.sublist(0, 4)) == 'RIFF' &&
      String.fromCharCodes(bytes.sublist(8, 12)) == 'WEBP') {
    return 'image/webp';
  }

  return null;
}

class CategoryConfirmationScreen extends StatefulWidget {
  final XFile image;
  final Uint8List previewBytes;
  final String description;

  final AiImagePredictor? predictor;
  final ValueChanged<String>? onPreviewConfirmed;

  final AiPredictionSession? predictionSession;

  const CategoryConfirmationScreen({
    super.key,
    required this.image,
    required this.previewBytes,
    required this.description,
    this.predictionSession,
  }) : predictor = null,
       onPreviewConfirmed = null;

  // Isolated preview for automated tests.
  // Never submit mock predictions as real reports.
  const CategoryConfirmationScreen.preview({
    super.key,
    required this.image,
    required this.previewBytes,
    required this.description,
    required AiImagePredictor this.predictor,
    required ValueChanged<String> this.onPreviewConfirmed,
    this.predictionSession,
  });

  bool get isPreview => onPreviewConfirmed != null;
  bool get canAnalyze => isPreview || predictionSession != null;

  @override
  State<CategoryConfirmationScreen> createState() =>
      _CategoryConfirmationScreenState();
}

class _CategoryConfirmationScreenState
    extends State<CategoryConfirmationScreen> {
  String _t(String arabic, String english) {
    return mounted ? context.bi(arabic, english) : arabic;
  }

  static const Color primaryBlue = Color(0xFF123B5D);
  static const Color buttonBlue = Color(0xFF0057C8);

  AiPredictionModel? _prediction;

  String? _selectedCategory;
  String? _error;

  bool _isAnalyzing = false;
  bool _navigating = false;
  bool _manuallySelected = false;

  DateTime? _retryAvailableAt;
  Timer? _refreshTimer;

  Map<String, String> get categories => {
    for (final key in ReportCategories.current) key: context.categoryLabel(key),
  };

  bool get _sessionInvalidated =>
      widget.predictionSession?.isInvalidated == true;

  bool get _canRetry {
    final availableAt = _retryAvailableAt;

    return !_isAnalyzing &&
        !_sessionInvalidated &&
        (availableAt == null || !DateTime.now().isBefore(availableAt));
  }

  bool get _canContinue =>
      !_isAnalyzing &&
      !_navigating &&
      !_sessionInvalidated &&
      _selectedCategory != null &&
      categories.containsKey(_selectedCategory);

  @override
  void initState() {
    super.initState();

    if (widget.canAnalyze) {
      _isAnalyzing = true;

      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _analyzeImage(initial: true);
        }
      });
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();

    // The parent reporting screen owns the session.
    // Returning to that screen must not invalidate it.
    super.dispose();
  }

  void _scheduleRefresh() {
    _refreshTimer?.cancel();

    final now = DateTime.now();
    final retryAt = _retryAvailableAt;
    final expiresAt = _prediction?.expiresAt;

    final deadlines = <DateTime>[
      if (retryAt != null && retryAt.isAfter(now)) retryAt,
      if (expiresAt != null && expiresAt.isAfter(now)) expiresAt,
    ];

    if (deadlines.isEmpty) return;

    deadlines.sort();

    _refreshTimer = Timer(deadlines.first.difference(now), () {
      if (!mounted) return;

      setState(() {
        if (_sessionInvalidated) {
          _prediction = null;
          _selectedCategory = null;

          _error = _t(
            'لم تعد جلسة التحليل صالحة. يرجى الرجوع واختيار الصورة مرة أخرى.',
            'The analysis session is no longer valid. Go back and select the image again.',
          );
        } else if (_prediction?.isExpired == true) {
          _prediction = null;

          if (!_manuallySelected || !widget.isPreview) {
            _selectedCategory = null;
          }

          _error = _t(
            'انتهت صلاحية نتيجة التحليل. يمكنك إعادة التحليل أو اختيار التصنيف يدوياً.',
            'The analysis result expired. Retry analysis or select a category manually.',
          );
        }
      });

      _scheduleRefresh();
    });
  }

  Future<void> _analyzeImage({bool initial = false}) async {
    final predictor = widget.predictor ?? widget.predictionSession?.predictor;

    if (predictor == null) return;

    if (!initial && !_canRetry) return;

    final originalBytes = Uint8List.fromList(widget.previewBytes);

    final mimeType = detectAiImageMimeType(originalBytes);

    setState(() {
      _isAnalyzing = true;
      _prediction = null;
      _error = null;
      _retryAvailableAt = null;
      _selectedCategory = null;
      _manuallySelected = false;
    });

    try {
      if (mimeType == null) {
        throw const AiPredictionException('صيغة الصورة غير مدعومة.');
      }

      final session = widget.predictionSession;

      final AiPredictionModel result;

      if (session != null) {
        if (!session.matchesImage(originalBytes, mimeType)) {
          throw const AiPredictionException(
            'الصورة لا تتطابق مع جلسة التحليل.',
          );
        }

        // Initial navigation reuses the existing session.
        // Only the retry button requests an explicit retry.
        result = await session.analyze(retry: !initial);
      } else {
        // Fallback for isolated standalone widget tests.
        result = await predictor(imageBytes: originalBytes, mimeType: mimeType);
      }

      if (!mounted) return;

      if (_sessionInvalidated) {
        throw const AiPredictionException('لم تعد جلسة التحليل صالحة.');
      }

      if (result.isExpired) {
        throw const AiPredictionException('انتهت صلاحية نتيجة التحليل.');
      }

      setState(() {
        _prediction = result;

        final predictedCategory = result.aiPredictedCategory;

        if (!_manuallySelected &&
            !result.requiresManualSelection &&
            predictedCategory != null &&
            categories.containsKey(predictedCategory)) {
          _selectedCategory = predictedCategory;
        }
      });
    } on AiPredictionException catch (error) {
      if (!mounted) return;

      setState(() {
        _error = error.message;

        if (_sessionInvalidated) {
          _prediction = null;
          _selectedCategory = null;
        }

        if (error.retryAfterSeconds != null && error.retryAfterSeconds! > 0) {
          _retryAvailableAt = DateTime.now().add(
            Duration(seconds: error.retryAfterSeconds!),
          );
        }
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _error = _t(
          'تعذر تحليل الصورة. يمكنك اختيار التصنيف يدوياً.',
          'Unable to analyze the image. You can select a category manually.',
        );
      });
    } finally {
      if (mounted) {
        setState(() {
          _isAnalyzing = false;
        });

        _scheduleRefresh();
      }
    }
  }

  void _showCategoryPicker() {
    if (!mounted || _navigating || _sessionInvalidated) return;

    final pickerDirection = Directionality.of(context);
    final pickerTitle = _t('اختيار تصنيف المشكلة', 'Select issue category');
    final pickerCategories = Map<String, String>.of(categories);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return Directionality(
          textDirection: pickerDirection,
          child: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    pickerTitle,
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.bold,
                      color: primaryBlue,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ...pickerCategories.entries.map(
                    (entry) => ListTile(
                      key: ValueKey('category-${entry.key}'),
                      title: Text(entry.value),
                      leading: Icon(
                        _selectedCategory == entry.key
                            ? Icons.radio_button_checked
                            : Icons.radio_button_unchecked,
                        color: buttonBlue,
                      ),
                      onTap: () {
                        if (mounted && !_sessionInvalidated) {
                          setState(() {
                            _selectedCategory = entry.key;
                            _manuallySelected = true;
                          });
                        }

                        Navigator.pop(sheetContext);
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _nextStep() async {
    if (_sessionInvalidated) {
      setState(() {
        _prediction = null;
        _selectedCategory = null;

        _error = _t(
          'لم تعد جلسة التحليل صالحة. يرجى الرجوع واختيار الصورة مرة أخرى.',
          'The analysis session is no longer valid. Go back and select the image again.',
        );
      });

      return;
    }

    if (!_canContinue) return;

    final prediction = _prediction;

    if (prediction?.isExpired == true) {
      setState(() {
        _prediction = null;

        if (!_manuallySelected || !widget.isPreview) {
          _selectedCategory = null;
        }

        _error = _t(
          'انتهت صلاحية التحليل. يرجى تأكيد التصنيف يدوياً.',
          'The analysis expired. Confirm the category manually.',
        );
      });

      return;
    }

    final category = _selectedCategory!;

    if (widget.isPreview) {
      // Preview results never enter real report submission.
      widget.onPreviewConfirmed?.call(category);

      return;
    }

    setState(() => _navigating = true);

    try {
      // Freeze exactly the bytes sent for prediction. Do not re-read the
      // original file path, which may have changed during GPS confirmation.
      final bytes = Uint8List.fromList(widget.previewBytes);
      final mime = detectAiImageMimeType(bytes);
      final extension = switch (mime) {
        'image/jpeg' => 'jpg',
        'image/png' => 'png',
        'image/webp' => 'webp',
        _ => null,
      };
      final image = XFile.fromData(
        bytes,
        mimeType: mime,
        name: extension == null ? widget.image.name : 'report.$extension',
      );
      final reset = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (context) => LocationConfirmationScreen(
            image: image,
            description: widget.description,
            category: category,
            severity: prediction?.severity ?? 'unknown',
            predictionId: prediction?.predictionId,
            predictionExpiresAt: prediction?.expiresAt,
            expectedOwnerId: widget.predictionSession?.ownerId,
          ),
        ),
      );
      if (reset == true && mounted) {
        widget.predictionSession?.discardPrediction();
        setState(() {
          _prediction = null;
          _selectedCategory = null;
          _manuallySelected = false;
          _error = _t(
            'نتيجة التحليل غير متاحة. أعد التحليل أو اختر التصنيف يدوياً.',
            'Analysis result unavailable. Retry or select a category manually.',
          );
        });
        _scheduleRefresh();
      }
    } finally {
      if (mounted) {
        setState(() => _navigating = false);
      }
    }
  }

  Color _priorityColor(String? priority) {
    switch (priority) {
      case 'low':
        return Colors.green;

      case 'medium':
        return Colors.orange.shade800;

      case 'high':
        return Colors.red;

      default:
        return Colors.grey;
    }
  }

  Widget _section(List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildPrediction() {
    if (!widget.canAnalyze) {
      return _section([
        Text(
          _t('اختيار التصنيف يدوياً', 'Select category manually'),
          style: const TextStyle(
            color: primaryBlue,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          _t(
            'خدمة تحليل الصور غير مفعلة حالياً. اختاري التصنيف المناسب للمشكلة.',
            'Image analysis is disabled. Select the appropriate issue category.',
          ),
        ),
      ]);
    }

    if (_sessionInvalidated) {
      return _section([
        Icon(Icons.error_outline, color: Colors.orange.shade800, size: 32),
        const SizedBox(height: 10),
        Text(
          _t(
            'لم تعد جلسة التحليل صالحة. يرجى الرجوع واختيار الصورة مرة أخرى.',
            'The analysis session is no longer valid. Go back and select the image again.',
          ),
          key: const Key('ai-session-invalidated'),
        ),
      ]);
    }

    if (_isAnalyzing) {
      return _section([
        const Center(child: CircularProgressIndicator(color: buttonBlue)),
        const SizedBox(height: 16),
        Center(
          child: Text(
            _t('جاري تحليل الصورة...', 'Analyzing image...'),
            key: const Key('ai-loading'),
          ),
        ),
      ]);
    }

    if (_error != null) {
      return _section([
        Icon(Icons.error_outline, color: Colors.orange.shade800, size: 32),
        const SizedBox(height: 10),
        Text(_error!, key: const Key('ai-error')),
        const SizedBox(height: 10),
        Text(
          _t(
            'يمكنك متابعة اختيار التصنيف يدوياً.',
            'You can continue by selecting a category manually.',
          ),
        ),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          key: const Key('ai-retry'),
          onPressed: _canRetry ? () => _analyzeImage() : null,
          icon: const Icon(Icons.refresh),
          label: Text(
            _canRetry
                ? _t('إعادة التحليل', 'Retry analysis')
                : _t(
                    'يرجى الانتظار قبل المحاولة',
                    'Please wait before retrying',
                  ),
          ),
        ),
      ]);
    }

    final prediction = _prediction;

    if (prediction == null) {
      return const SizedBox.shrink();
    }

    final predictedCategory = prediction.aiPredictedCategory;

    final predictedLabel =
        categories[predictedCategory] ??
        _t('تصنيف غير معروف', 'Unknown category');

    final priority = prediction.suggestedPriority;

    return _section([
      Row(
        children: [
          const Icon(Icons.auto_awesome, color: buttonBlue),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.isPreview
                  ? _t(
                      'نتيجة تحليل الصورة — اختبار معزول',
                      'Image analysis result - Isolated test',
                    )
                  : _t('نتيجة تحليل الصورة', 'Image analysis result'),
              softWrap: true,
              style: const TextStyle(
                color: buttonBlue,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text(
        _t('التصنيف المتوقع', 'Predicted category'),
        style: const TextStyle(color: Colors.grey),
      ),
      const SizedBox(height: 6),
      Text(
        predictedLabel,
        key: const Key('ai-predicted-category'),
        style: const TextStyle(
          fontSize: 22,
          color: primaryBlue,
          fontWeight: FontWeight.bold,
        ),
      ),
      const SizedBox(height: 18),
      Text(
        _t(
          'نسبة الثقة: ${prediction.confidencePercentage.toStringAsFixed(0)}%',
          'Confidence: ${prediction.confidencePercentage.toStringAsFixed(0)}%',
        ),
        key: const Key('ai-confidence'),
      ),
      const SizedBox(height: 8),
      LinearProgressIndicator(
        value: prediction.aiConfidence,
        color: buttonBlue,
        backgroundColor: const Color(0xFFE8F1FF),
        borderRadius: BorderRadius.circular(5),
      ),
      const SizedBox(height: 18),
      Text(
        _t('الأولوية المقترحة', 'Suggested priority'),
        style: const TextStyle(color: Colors.grey),
      ),
      const SizedBox(height: 6),
      Text(
        context.bi(
          AiPredictionModel.priorityLabel(priority),
          switch (priority) {
            'low' => 'Low',
            'medium' => 'Medium',
            'high' => 'High',
            _ => 'Unspecified',
          },
        ),
        key: const Key('ai-priority'),
        style: TextStyle(
          color: _priorityColor(priority),
          fontWeight: FontWeight.bold,
          fontSize: 19,
        ),
      ),
      if (prediction.requiresManualSelection) ...[
        const SizedBox(height: 15),
        Text(
          _t(
            'لم يتم الوصول إلى تصنيف موثوق. يرجى اختيار التصنيف يدوياً.',
            'No reliable category was identified. Select the category manually.',
          ),
          key: const Key('ai-manual-required'),
          style: TextStyle(
            color: Colors.orange.shade800,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
      const SizedBox(height: 12),
      Text(
        _t(
          'النتيجة استرشادية، والقرار الرسمي والأولوية النهائية من صلاحيات الموظف.',
          'The result is advisory. The employee determines the official category and final priority.',
        ),
        style: const TextStyle(fontSize: 12, color: Colors.grey),
      ),
    ]);
  }

  Widget _buildSelectedCategory() {
    return _section([
      Text(
        _t('التصنيف المختار', 'Selected category'),
        style: const TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.bold,
          color: primaryBlue,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        _sessionInvalidated
            ? _t('لم يتم اختيار التصنيف', 'No category selected')
            : categories[_selectedCategory] ??
                  _t('لم يتم اختيار التصنيف', 'No category selected'),
        key: const Key('citizen-selected-category'),
        style: const TextStyle(fontSize: 19),
      ),
      const SizedBox(height: 15),
      SizedBox(
        width: double.infinity,
        child: OutlinedButton.icon(
          key: const Key('change-category'),
          onPressed: _navigating || _sessionInvalidated
              ? null
              : _showCategoryPicker,
          icon: const Icon(Icons.edit_outlined),
          label: Text(
            _selectedCategory == null
                ? _t('اختيار التصنيف', 'Select category')
                : _t('تغيير التصنيف', 'Change category'),
          ),
          style: OutlinedButton.styleFrom(
            foregroundColor: buttonBlue,
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
        ),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: Directionality.of(context),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FA),
        appBar: AppBar(
          title: Text(_t('مراجعة التصنيف', 'Review classification')),
          centerTitle: true,
          backgroundColor: primaryBlue,
          foregroundColor: Colors.white,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.memory(
                        widget.previewBytes,
                        height: 230,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          return Container(
                            height: 230,
                            color: Colors.white,
                            child: Center(
                              child: Text(
                                _t(
                                  'تعذر عرض الصورة',
                                  'Unable to display image',
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    const SizedBox(height: 20),

                    _buildPrediction(),

                    const SizedBox(height: 20),

                    _buildSelectedCategory(),

                    const SizedBox(height: 25),

                    SizedBox(
                      height: 55,
                      child: ElevatedButton.icon(
                        key: const Key('confirm-category'),
                        onPressed: _canContinue ? _nextStep : null,
                        icon: const Icon(Icons.check_circle_outline),
                        label: Text(
                          _t(
                            'تأكيد التصنيف والمتابعة',
                            'Confirm category and continue',
                          ),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: buttonBlue,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(height: 15),

                    Text(
                      widget.isPreview
                          ? _t(
                              'وضع اختبار معزول دون إرسال البلاغ.',
                              'Isolated test mode without report submission.',
                            )
                          : _t(
                              'سيتم تأكيد الموقع باستخدام GPS قبل إرسال البلاغ.',
                              'The location will be confirmed using GPS before submitting the report.',
                            ),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.grey, fontSize: 13),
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

import '../../../core/l10n/ui_language.dart';
import '../logic/report_time.dart';
import 'correction_remote_evidence.dart';

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/services/report_service.dart';
import '../../../core/services/correction_request_api_service.dart';
import '../../../models/report_model.dart';
import '../logic/correction_review_logic.dart';
import 'correction_decision_form.dart';
import 'correction_labels.dart';
import 'report_card.dart';

class CityCorrectionRequestsPanel extends StatefulWidget {
  final String reportId;
  final ReportModel report;
  final bool isEmployee;
  final ReportService service;

  final CorrectionRequestApiService? correctionApi;
  final bool useCorrectionApi;

  final void Function(String) onReportChanged;

  const CityCorrectionRequestsPanel({
    super.key,
    required this.reportId,
    required this.report,
    required this.isEmployee,
    required this.service,
    required this.onReportChanged,
    this.correctionApi,
    this.useCorrectionApi = correctionApiEnabled,
  });

  @override
  State<CityCorrectionRequestsPanel> createState() =>
      _CityCorrectionRequestsPanelState();
}

class _CityCorrectionRequestsPanelState
    extends State<CityCorrectionRequestsPanel> {
  final _reason = TextEditingController();
  final _form = GlobalKey<FormState>();

  late final CorrectionRequestApiService _correctionApi;

  // Camera evidence.
  final ImagePicker _imagePicker = ImagePicker();

  Uint8List? _evidenceBytes;

  bool _cameraBusy = false;

  String? _cameraError;

  static const int _maxImageBytes = 5 * 1024 * 1024;

  String _type = 'incorrect_status';

  bool _busy = false;

  String? _error;

  late final Stream<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _requests;

  static const _types = {
    'incorrect_category': CorrectionReason.incorrectCategory,
    'incorrect_status': CorrectionReason.incorrectStatus,
    'incorrect_location': CorrectionReason.incorrectLocation,
    'other': CorrectionReason.other,
  };

  static const _labels = {
    'incorrect_category': 'التصنيف غير صحيح',
    'incorrect_status': 'حالة البلاغ غير صحيحة',
    'incorrect_location': 'الموقع غير صحيح',
    'other': 'سبب آخر',
    'pending': 'قيد الانتظار',
    'accepted': 'تم القبول',
    'rejected': 'تم الرفض',
    'in_progress': 'قيد الإصلاح',
    'resolved': 'تم الحل',
    'approved': 'تم الاعتماد',
    'awaiting_review': 'بانتظار المراجعة',
  };

  String _label(String value) {
    final normalized = value.trim().toLowerCase().replaceAll(' ', '_');

    return localizedCorrectionLabel(
      context,
      normalized,
      _labels[normalized] ?? reportLabel(value),
    );
  }

  @override
  void initState() {
    super.initState();

    _correctionApi = widget.correctionApi ?? CorrectionRequestApiService();

    _requests = widget.service.watchCorrectionRequests(widget.reportId);
  }

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  // Capture a new image using the camera only.
  Future<void> _captureEvidence() async {
    if (_busy || _cameraBusy || widget.isEmployee) {
      return;
    }

    FocusScope.of(context).unfocus();

    setState(() {
      _cameraBusy = true;
      _cameraError = null;
    });

    try {
      final image = await _imagePicker.pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: CameraDevice.rear,
        imageQuality: 80,
        maxWidth: 1600,
        maxHeight: 1600,
      );

      if (!mounted || image == null) {
        return;
      }

      final length = await image.length();

      if (length <= 0 || length > _maxImageBytes) {
        if (!mounted) return;

        setState(() {
          _cameraError = context.bi(
            'حجم الصورة غير صالح. الحد الأقصى 5 ميغابايت.',
            'Invalid image size. Maximum size is 5 MB.',
          );
        });

        return;
      }

      final bytes = await image.readAsBytes();

      if (!mounted) return;

      if (bytes.isEmpty || bytes.length > _maxImageBytes) {
        setState(() {
          _cameraError = context.bi(
            'تعذر قراءة الصورة أو أن حجمها كبير.',
            'Unable to read the image or its size is too large.',
          );
        });

        return;
      }

      setState(() {
        _evidenceBytes = bytes;
        _cameraError = null;
        _error = null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _cameraError = context.bi(
            'تعذر التقاط الصورة. تحقق من صلاحيات الكاميرا وحاول مجدداً.',
            'Unable to capture an image. Check camera permissions and try again.',
          );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _cameraBusy = false;
        });
      }
    }
  }

  // Remove the selected evidence.
  void _removeEvidence() {
    if (_busy || _cameraBusy) return;

    setState(() {
      _evidenceBytes = null;
      _cameraError = null;
      _error = null;
    });
  }

  // Camera evidence interface.
  Widget _cameraEvidenceSection() {
    final hasImage = _evidenceBytes != null;

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              context.bi(
                'صورة توضيحية للمشكلة (اختياري)',
                'Supporting image (optional)',
              ),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 8),

            Text(
              context.bi(
                'يمكنك التقاط صورة جديدة لتوضيح المشكلة للموظف.',
                'Capture a new image to explain the issue to the employee.',
              ),
            ),

            const SizedBox(height: 12),

            if (hasImage) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.memory(
                  _evidenceBytes!,
                  height: 220,
                  width: double.infinity,
                  fit: BoxFit.cover,
                  errorBuilder: (context, error, stackTrace) {
                    return SizedBox(
                      height: 150,
                      child: Center(
                        child: Text(
                          context.bi(
                            'تعذر عرض الصورة',
                            'Unable to display image',
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),

              const SizedBox(height: 8),

              Text(
                context.bi(
                  'حجم الصورة: ${(_evidenceBytes!.length / 1024 / 1024).toStringAsFixed(2)} MB',
                  'Image size: ${(_evidenceBytes!.length / 1024 / 1024).toStringAsFixed(2)} MB',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),

              const SizedBox(height: 12),

              OutlinedButton.icon(
                key: const Key('retake-correction-evidence'),
                onPressed: _busy || _cameraBusy ? null : _captureEvidence,
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(context.bi('إعادة التقاط الصورة', 'Retake image')),
              ),

              OutlinedButton.icon(
                key: const Key('remove-correction-evidence'),
                onPressed: _busy || _cameraBusy ? null : _removeEvidence,
                icon: const Icon(Icons.delete_outline),
                label: Text(context.bi('حذف الصورة', 'Remove image')),
              ),

              const SizedBox(height: 8),

              Text(
                widget.useCorrectionApi
                    ? context.bi(
                        'سيتم إرفاق الصورة بطلب التصحيح عند الإرسال.',
                        'The image will be attached when the request is submitted.',
                      )
                    : context.bi(
                        'الصورة محفوظة مؤقتاً للمعاينة فقط. إرسال الصور غير متاح حتى اكتمال ربط التخزين.',
                        'The image is temporarily saved for preview only. Image submission is unavailable until storage integration is complete.',
                      ),
                style: TextStyle(
                  fontSize: 12,
                  color: widget.useCorrectionApi
                      ? Colors.green.shade800
                      : Colors.orange.shade900,
                ),
              ),
            ] else ...[
              OutlinedButton.icon(
                key: const Key('capture-correction-evidence'),
                onPressed: _busy || _cameraBusy ? null : _captureEvidence,
                icon: const Icon(Icons.camera_alt_outlined),
                label: Text(
                  _cameraBusy
                      ? context.bi('جاري فتح الكاميرا...', 'Opening camera...')
                      : context.bi('التقاط صورة', 'Capture image'),
                ),
              ),
            ],

            if (_cameraBusy) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],

            if (_cameraError != null) ...[
              const SizedBox(height: 8),

              Text(
                _cameraError!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
    );
  }

  // Submit correction with optional camera evidence.
  Future<void> _submit() async {
    if (_busy ||
        _cameraBusy ||
        widget.isEmployee ||
        !(_form.currentState?.validate() ?? false)) {
      return;
    }

    // Preserve the original restriction when the API is disabled.
    if (_evidenceBytes != null && !widget.useCorrectionApi) {
      setState(() {
        _error = context.bi(
          'إرسال الصور غير متاح حالياً. احذف الصورة لإرسال الطلب دون مرفق.',
          'Image submission is currently unavailable. Remove the image to submit without an attachment.',
        );
      });

      return;
    }

    FocusScope.of(context).unfocus();

    final reportId = widget.reportId;
    final reasonType = _type;
    final reason = _reason.text.trim();
    final imageBytes = _evidenceBytes;

    setState(() {
      _busy = true;
      _error = null;
    });

    try {
      if (widget.useCorrectionApi) {
        // Backend supports image and text-only requests.
        await _correctionApi.submitCorrectionRequest(
          reportId: reportId,
          reasonType: reasonType,
          reason: reason,
          imageBytes: imageBytes,
        );
      } else {
        // Original text-only Firestore flow.
        await widget.service.submitCorrectionRequest(
          reportId: reportId,
          reasonType: reasonType,
          reason: reason,
        );
      }

      if (!mounted) return;

      _reason.clear();
      widget.onReportChanged(reportId);

      setState(() {
        _evidenceBytes = null;
        _cameraError = null;
        _error = null;
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi(
              'تم إرسال طلب التصحيح بنجاح',
              'Correction request submitted successfully',
            ),
          ),
        ),
      );
    } on CorrectionApiException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = widget.useCorrectionApi
              ? context.bi(
                  'تعذر تأكيد إرسال الطلب. تحقق من قائمة طلباتك قبل إعادة الإرسال.',
                  'Unable to confirm submission. Check your requests before submitting again.',
                )
              : context.bi(
                  'تعذر إرسال الطلب. تحقق من الاتصال والصلاحيات.',
                  'Unable to submit request. Check connection and permissions.',
                );
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'accepted':
        return Colors.green.shade700;

      case 'rejected':
        return Colors.red.shade700;

      case 'pending':
        return Colors.orange.shade800;

      default:
        return Colors.grey;
    }
  }

  Widget _originalReport() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.bi(
                'معلومات البلاغ المرتبط بالطلب',
                'Linked report information',
              ),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 12),

            Text(
              context.bi(
                'رقم البلاغ: ${widget.reportId}',
                'Report ID: ${widget.reportId}',
              ),
            ),

            const SizedBox(height: 6),

            Text(
              context.bi(
                'التصنيف: ${localizedCorrectionReportCategory(context, widget.report)}',
                'Category: ${localizedCorrectionReportCategory(context, widget.report)}',
              ),
            ),

            const SizedBox(height: 6),

            Text(
              context.bi(
                'الحالة: ${_label(widget.report.status)}',
                'Status: ${_label(widget.report.status)}',
              ),
            ),

            const SizedBox(height: 6),

            Text(
              context.bi(
                'الوصف: ${widget.report.description.trim().isEmpty ? "لا يوجد وصف" : widget.report.description}',
                'Description: ${widget.report.description.trim().isEmpty ? "No description" : widget.report.description}',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _citizenForm() {
    return Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.bi(
              'الإبلاغ عن معلومات غير صحيحة',
              'Report incorrect information',
            ),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 8),

          Text(
            context.bi(
              'حدد المعلومات غير الصحيحة واشرح المشكلة ليتمكن الموظف من مراجعة طلبك.',
              'Identify the incorrect information and explain the issue so an employee can review your request.',
            ),
          ),

          const SizedBox(height: 12),

          _originalReport(),

          const SizedBox(height: 16),

          DropdownButtonFormField<String>(
            initialValue: _type,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: context.bi('نوع الخطأ', 'Issue type'),
              border: const OutlineInputBorder(),
            ),
            items: _types.keys.map((type) {
              return DropdownMenuItem(value: type, child: Text(_label(type)));
            }).toList(),
            onChanged: _busy || _cameraBusy
                ? null
                : (value) {
                    if (value != null) {
                      setState(() {
                        _type = value;
                      });
                    }
                  },
          ),

          const SizedBox(height: 16),

          TextFormField(
            controller: _reason,
            maxLength: 500,
            maxLines: 4,
            enabled: !_busy && !_cameraBusy,
            decoration: InputDecoration(
              labelText: context.bi(
                'شرح المشكلة (إجباري)',
                'Issue explanation (required)',
              ),
              hintText: context.bi(
                'اكتب المعلومات التي تحتاج إلى تصحيح',
                'Describe the information that needs correction',
              ),
              border: const OutlineInputBorder(),
              alignLabelWithHint: true,
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return context.bi(
                  'يرجى كتابة شرح المشكلة',
                  'Please describe the issue',
                );
              }

              if (value.trim().runes.length > 500) {
                return context.bi(
                  'الحد الأقصى 500 حرف',
                  'Maximum 500 characters',
                );
              }

              return null;
            },
          ),

          // Optional camera evidence.
          _cameraEvidenceSection(),

          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),

          FilledButton.icon(
            onPressed: _busy || _cameraBusy ? null : _submit,
            icon: const Icon(Icons.send_outlined),
            label: Text(
              _busy
                  ? context.bi('جاري إرسال الطلب...', 'Submitting request...')
                  : context.bi(
                      'إرسال طلب التصحيح',
                      'Submit correction request',
                    ),
            ),
          ),

          if (_busy) ...[
            const SizedBox(height: 8),
            const LinearProgressIndicator(),
          ],
        ],
      ),
    );
  }

  Widget _requestCard(QueryDocumentSnapshot<Map<String, dynamic>> request) {
    final data = request.data();

    final reasonType = data['reasonType']?.toString() ?? 'unknown';

    final type = _types[reasonType];

    final status = data['status']?.toString() ?? 'unknown';

    final created = reportTime(data['createdAt']);
    final decided = reportTime(data['decidedAt']);
    final decisionReason = data['decisionReason']?.toString().trim();

    final statusColor = _statusColor(status);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _label(reasonType),
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),

            const SizedBox(height: 8),

            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Chip(
                label: Text(
                  _label(status),
                  style: TextStyle(color: statusColor),
                ),
                avatar: Icon(Icons.info_outline, color: statusColor, size: 18),
              ),
            ),

            const SizedBox(height: 8),

            Text(
              context.bi('شرح المشكلة:', 'Issue explanation:'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),

            Text(data['reason']?.toString() ?? ''),

            if (created != null)
              Text(
                context.bi(
                  'تاريخ الطلب ${localizedReportTime(created, isArabic: context.isArabic)}',
                  'Request date ${localizedReportTime(created, isArabic: context.isArabic)}',
                ),
              ),
            if (data['hasImage'] == true)
              CorrectionRemoteEvidence(
                key: ValueKey('evidence-${widget.reportId}-${request.id}'),
                reportId: widget.reportId,
                requestId: request.id,
                hasImage: true,
                api: _correctionApi,
                enabled: widget.useCorrectionApi,
              ),
            if (status != 'pending' && decided != null)
              Text(
                context.bi(
                  'تاريخ القرار ${localizedReportTime(decided, isArabic: context.isArabic)}',
                  'Decision date ${localizedReportTime(decided, isArabic: context.isArabic)}',
                ),
              ),
            if (decisionReason != null && decisionReason.isNotEmpty) ...[
              const SizedBox(height: 12),

              const Divider(),

              Text(
                status == 'rejected'
                    ? context.bi('سبب الرفض:', 'Rejection reason:')
                    : context.bi('ملاحظة الموظف:', 'Employee note:'),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),

              Text(decisionReason),
            ],

            if (data['reopened'] == true)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  context.bi(
                    'تمت إعادة فتح البلاغ',
                    'The report has been reopened',
                  ),
                ),
              ),

            if (widget.isEmployee && type != null && status == 'pending')
              CorrectionDecisionForm(
                key: ValueKey(request.id),

                requestId: request.id,

                reportId: widget.reportId,

                reasonType: type,

                requestStatus: status,

                complaintReviewStatus:
                    widget.report.reviewStatus ?? 'awaiting_review',

                complaintStatus: widget.report.status,

                isPreview: false,

                onSubmit: (draft) async {
                  final reportId = widget.reportId;

                  await widget.service.decideCorrectionRequest(
                    reportId: reportId,
                    requestId: request.id,
                    decision: draft.decision.name,
                    decisionReason: draft.decisionReason,
                    reopenResolved: draft.reopenResolved,
                  );

                  if (mounted) {
                    widget.onReportChanged(reportId);
                  }
                },
              ),
          ],
        ),
      ),
    );
  }

  Widget _requestsList() {
    return StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
      stream: _requests,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.bi(
                'تعذر تحميل طلبات التصحيح',
                'Unable to load correction requests',
              ),
              textAlign: TextAlign.center,
            ),
          );
        }

        if (!snapshot.hasData) {
          return const LinearProgressIndicator();
        }

        final requests = snapshot.data!;

        if (requests.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              context.bi(
                'لا توجد طلبات تصحيح حالياً',
                'No correction requests yet',
              ),
              textAlign: TextAlign.center,
            ),
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: requests.map(_requestCard).toList(),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: Directionality.of(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!widget.isEmployee) ...[
            _citizenForm(),

            const SizedBox(height: 24),
          ],

          Text(
            widget.isEmployee
                ? context.bi(
                    'طلبات التصحيح الواردة',
                    'Incoming correction requests',
                  )
                : context.bi(
                    'طلبات التصحيح الخاصة بي',
                    'My correction requests',
                  ),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          _requestsList(),
        ],
      ),
    );
  }
}

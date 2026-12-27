import '../../../core/l10n/ui_language.dart';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

import '../../../core/services/report_service.dart';
import '../../../core/services/correction_request_api_service.dart';
import '../../../models/report_model.dart';

import '../logic/correction_review_logic.dart';
import '../widgets/correction_decision_form.dart';
import '../widgets/correction_labels.dart';
import '../widgets/correction_remote_evidence.dart';

class CorrectionRequestDetailsScreen extends StatefulWidget {
  final String requestId;
  final ReportModel report;

  final ImageProvider<Object>? evidenceImage;

  final CorrectionRequestApiService? correctionApi;

  final bool useCorrectionApi;

  const CorrectionRequestDetailsScreen({
    super.key,
    required this.requestId,
    required this.report,
    this.evidenceImage,
    this.correctionApi,
    this.useCorrectionApi = correctionApiEnabled,
  });

  @override
  State<CorrectionRequestDetailsScreen> createState() =>
      _CorrectionRequestDetailsScreenState();
}

class _CorrectionRequestDetailsScreenState
    extends State<CorrectionRequestDetailsScreen> {
  final ReportService _service = ReportService();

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
      _labels[normalized] ?? 'غير معروف',
    );
  }

  @override
  void initState() {
    super.initState();

    _requests = _service.watchCorrectionRequests(widget.report.reportId);
  }

  Widget _detail(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),

          const SizedBox(height: 5),

          SelectableText(value),
        ],
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),

      child: Padding(
        padding: const EdgeInsets.all(16),

        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,

          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            const Divider(),

            ...children,
          ],
        ),
      ),
    );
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

  String _dateLabel(dynamic value) {
    if (value is! Timestamp) {
      return context.bi('غير متوفر', 'Unavailable');
    }

    final date = value.toDate();

    String two(int n) => n.toString().padLeft(2, '0');

    return '${date.year}/${two(date.month)}/${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  Widget _requestDetails(Map<String, dynamic> data) {
    final status = data['status']?.toString() ?? 'unknown';

    final reasonType = data['reasonType']?.toString() ?? 'unknown';

    final type = _types[reasonType];

    final decisionReason = data['decisionReason']?.toString().trim();

    // New requests contain hasImage.
    // Legacy requests without the field remain supported.
    final hasImage = data['hasImage'] == true;

    return ListView(
      padding: const EdgeInsets.all(16),

      children: [
        // Linked complaint information.
        _section(
          context.bi('معلومات البلاغ المرتبط', 'Linked report information'),
          [
            _detail(
              context.bi('رقم البلاغ', 'Report ID'),
              widget.report.reportId,
            ),

            _detail(
              context.bi('التصنيف', 'Category'),
              localizedCorrectionReportCategory(context, widget.report),
            ),

            _detail(
              context.bi(
                'حالة البلاغ عند تحميل البيانات',
                'Report status when loaded',
              ),
              _label(widget.report.status),
            ),

            _detail(
              context.bi('حالة مراجعة البلاغ', 'Report review status'),
              _label(widget.report.reviewStatus ?? 'awaiting_review'),
            ),

            _detail(
              context.bi('الوصف', 'Description'),
              widget.report.description.trim().isEmpty
                  ? context.bi('لا يوجد وصف', 'No description')
                  : widget.report.description,
            ),
          ],
        ),

        // Correction request information.
        _section(
          context.bi('معلومات طلب التصحيح', 'Correction request information'),
          [
            _detail(context.bi('رقم الطلب', 'Request ID'), widget.requestId),

            _detail(context.bi('نوع الخطأ', 'Issue type'), _label(reasonType)),

            _detail(
              context.bi('شرح المواطن', 'Citizen explanation'),
              data['reason']?.toString() ?? '',
            ),

            _detail(
              context.bi('تاريخ الإرسال', 'Submission date'),
              _dateLabel(data['createdAt']),
            ),

            const SizedBox(height: 8),

            Text(
              context.bi('حالة طلب التصحيح', 'Correction request status'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 5),

            Align(
              alignment: AlignmentDirectional.centerStart,

              child: Chip(
                avatar: Icon(Icons.info_outline, color: _statusColor(status)),

                label: Text(
                  _label(status),
                  style: TextStyle(color: _statusColor(status)),
                ),
              ),
            ),
          ],
        ),

        // Retrieve protected correction evidence.
        CorrectionRemoteEvidence(
          key: ValueKey(
            'correction_evidence_${widget.report.reportId}_${widget.requestId}',
          ),

          reportId: widget.report.reportId,

          requestId: widget.requestId,

          hasImage: hasImage,

          localImage: widget.evidenceImage,

          api: widget.correctionApi,

          enabled: widget.useCorrectionApi,
        ),

        // Display the employee's completed decision.
        if (status == 'accepted' || status == 'rejected')
          _section(context.bi('قرار الموظف', 'Employee decision'), [
            _detail(context.bi('القرار', 'Decision'), _label(status)),

            _detail(
              status == 'rejected'
                  ? context.bi('سبب الرفض', 'Rejection reason')
                  : context.bi('ملاحظة الموظف', 'Employee note'),

              decisionReason == null || decisionReason.isEmpty
                  ? context.bi('لا توجد ملاحظات', 'No notes')
                  : decisionReason,
            ),

            _detail(
              context.bi('تاريخ القرار', 'Decision date'),
              _dateLabel(data['decidedAt']),
            ),

            if (data['reopened'] == true)
              Container(
                padding: const EdgeInsets.all(12),

                decoration: BoxDecoration(
                  color: Colors.green.withValues(alpha: 0.08),

                  borderRadius: BorderRadius.circular(12),
                ),

                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: Colors.green.shade700,
                    ),

                    const SizedBox(width: 8),

                    Expanded(
                      child: Text(
                        context.bi(
                          'تمت إعادة فتح البلاغ',
                          'The report has been reopened',
                        ),

                        style: TextStyle(
                          color: Colors.green.shade700,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ]),

        // Only pending requests can be reviewed.
        if (status == 'pending' && type != null)
          CorrectionDecisionForm(
            key: ValueKey(widget.requestId),

            requestId: widget.requestId,

            reportId: widget.report.reportId,

            reasonType: type,

            requestStatus: status,

            complaintReviewStatus:
                widget.report.reviewStatus ?? 'awaiting_review',

            complaintStatus: widget.report.status,

            isPreview: false,

            onSubmit: (draft) async {
              await _service.decideCorrectionRequest(
                reportId: widget.report.reportId,

                requestId: widget.requestId,

                decision: draft.decision.name,

                decisionReason: draft.decisionReason,

                reopenResolved: draft.reopenResolved,
              );
            },
          ),

        if (status == 'pending' && type == null)
          _section(context.bi('تنبيه', 'Notice'), [
            Text(
              context.bi(
                'لا يمكن مراجعة هذا الطلب لأن نوع الخطأ غير معروف.',
                'This request cannot be reviewed because the issue type is unknown.',
              ),
            ),
          ]),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: Directionality.of(context),

      child: Scaffold(
        appBar: AppBar(
          title: Text(
            context.bi('تفاصيل طلب التصحيح', 'Correction request details'),
          ),
        ),

        body: SafeArea(
          child:
              StreamBuilder<List<QueryDocumentSnapshot<Map<String, dynamic>>>>(
                stream: _requests,

                builder: (context, snapshot) {
                  // Error state.
                  if (snapshot.hasError) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),

                        child: Column(
                          mainAxisSize: MainAxisSize.min,

                          children: [
                            const Icon(Icons.error_outline, size: 48),

                            const SizedBox(height: 12),

                            Text(
                              context.bi(
                                'تعذر تحميل تفاصيل الطلب.\nتحقق من الاتصال والصلاحيات.',
                                'Unable to load request details.\nCheck connection and permissions.',
                              ),

                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  }

                  // Loading state.
                  if (!snapshot.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }

                  // Find the selected correction request.
                  for (final request in snapshot.data!) {
                    if (request.id == widget.requestId) {
                      return _requestDetails(request.data());
                    }
                  }

                  // Request not found.
                  return Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,

                      children: [
                        const Icon(Icons.inbox_outlined, size: 48),

                        const SizedBox(height: 12),

                        Text(
                          context.bi(
                            'طلب التصحيح غير متوفر',
                            'Correction request unavailable',
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
        ),
      ),
    );
  }
}

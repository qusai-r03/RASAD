import 'package:flutter/material.dart';

import '../../../models/report_categories.dart';
import '../../../core/config/city_runtime.dart';

import '../../../app/router.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';
import '../../../models/user_role.dart';

import '../logic/complaint_review_draft.dart';
import '../logic/report_time.dart';
import '../widgets/complaint_review_form.dart';
import '../widgets/location_correction_form.dart';
import '../widgets/location_proposals_panel.dart';
import '../widgets/city_report_operations_panel.dart';
import '../widgets/city_audit_history_panel.dart';
import '../widgets/city_correction_requests_panel.dart';
import '../widgets/report_geographic_details.dart';
import '../widgets/report_card.dart';
import '../widgets/employee_report_editing_panel.dart';
import '../widgets/official_category_editor.dart';
import '../widgets/report_category_comparison.dart';

class ReportDetailsScreen extends StatefulWidget {
  final String reportId;

  final ReportService? service;
  const ReportDetailsScreen({super.key, required this.reportId, this.service});

  @override
  State<ReportDetailsScreen> createState() => _ReportDetailsScreenState();
}

class _ReportDetailsScreenState extends State<ReportDetailsScreen> {
  late final ReportService _reportService = widget.service ?? ReportService();

  bool _isUpdatingReport = false;

  late Future<ReportModel?> _reportFuture;
  late final String? _sessionId;
  late final UserRole? _sessionRole;

  bool get _sameSession =>
      _sessionId != null &&
      roleService.getCurrentUser()?.id == _sessionId &&
      roleService.getCurrentUserRole() == _sessionRole;

  bool get _isEmployee => roleService.getCurrentUserRole() == UserRole.employee;

  @override
  void initState() {
    super.initState();
    _sessionId = roleService.getCurrentUser()?.id;
    _sessionRole = roleService.getCurrentUserRole();

    _reportFuture = _reportService.getReportById(widget.reportId);
  }

  @override
  void didUpdateWidget(covariant ReportDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.reportId != widget.reportId) {
      _reportFuture = _reportService.getReportById(widget.reportId);
    }
  }

  // Refresh report data after a successful update.
  void _refreshReport(String reportId) {
    if (!mounted || widget.reportId != reportId) return;

    setState(() {
      _reportFuture = _reportService.getReportById(reportId);
    });
  }

  // Execute one report update at a time.
  Future<void> _performReportUpdate(Future<void> Function() operation) async {
    if (!_sameSession || !_isEmployee) {
      throw StateError('Only employees can update reports.');
    }

    if (_isUpdatingReport) {
      throw StateError('Another report update is in progress.');
    }

    setState(() => _isUpdatingReport = true);

    try {
      await operation();
    } finally {
      if (mounted) setState(() => _isUpdatingReport = false);
    }
  }

  // Save actual report priority.
  Future<void> _savePriority({
    required String category,
    required String priority,
  }) async {
    final reportId = widget.reportId;

    await _performReportUpdate(() async {
      await _reportService.updateReportPriority(
        reportId: reportId,
        priority: priority,
      );

      _refreshReport(reportId);
    });
  }

  // Save official category.
  Future<void> _saveOfficialCategory(String category) async {
    if (!_sameSession || !_isEmployee) {
      throw StateError('Only employees can update official categories.');
    }

    final reportId = widget.reportId;

    await _performReportUpdate(() async {
      await _reportService.updateOfficialCategory(
        reportId: reportId,
        officialCategory: category,
      );

      _refreshReport(reportId);
    });
  }

  Future<void> _submitDecision(
    String reportId,
    ComplaintReviewDraft draft,
  ) async {
    if (!mounted || widget.reportId != reportId || !_isEmployee) {
      throw StateError('Review unavailable.');
    }
    final errors = draft.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('\n'));
    await _performReportUpdate(() async {
      await _reportService.reviewComplaint(
        reportId: reportId,
        decision: draft.decision,
        officialCategory: draft.decision == 'approved'
            ? draft.officialCategory
            : null,
        priority: draft.decision == 'approved' ? draft.priority : null,
        rejectionReason: draft.decision == 'rejected'
            ? draft.rejectionReason
            : null,
      );
      _refreshReport(reportId);
    });
  }

  Future<void> _submitLocationCorrection(
    String reportId,
    ReportModel report,
    ComplaintLocationCorrectionDraft draft,
  ) async {
    if (!mounted ||
        widget.reportId != reportId ||
        !_isEmployee ||
        report.reviewStatus != 'approved') {
      throw StateError('Location proposal unavailable.');
    }
    await _performReportUpdate(() async {
      await _reportService.proposeLocationCorrection(
        reportId: reportId,
        latitude: draft.latitude,
        longitude: draft.longitude,
        reason: draft.reason,
      );

      _refreshReport(reportId);
    });
  }

  Widget _detailRow(String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(
              '$title:',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _buildReportDetails(ReportModel report) {
    final imageUrl = report.imageUrl;
    final awaitingReview = report.isAwaitingReview;
    final status = report.reviewStatus == 'rejected'
        ? 'rejected'
        : CityRuntime.review
        ? report.effectiveDisplayStatus
        : report.normalizedStatus;
    final location = [
      report.cityName,
      report.effectiveAreaName,
    ].whereType<String>().where((name) => name.trim().isNotEmpty).join(', ');
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 840),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (imageUrl != null && imageUrl.trim().isNotEmpty)
                    Image.network(
                      imageUrl.trim(),
                      height: 200,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const _ImageFallback(failed: true),
                    )
                  else
                    const _ImageFallback(),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          ReportCategories.label(report.displayCategory),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'بلاغ رقم ${report.reportId}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            ReportStatusBadge(status: status),
                            ReportPriorityBadge(priority: report.priority),
                          ],
                        ),
                        const Divider(height: 24),
                        if (location.isNotEmpty)
                          Row(
                            children: [
                              const Icon(Icons.location_on_outlined, size: 18),
                              const SizedBox(width: 6),
                              Expanded(child: Text(location)),
                            ],
                          ),
                        const SizedBox(height: 6),
                        Text(
                          'تاريخ التقديم: ${arabicReportTime(report.createdAt)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (report.reviewedAt != null)
                          Text(
                            'تاريخ المراجعة: ${arabicReportTime(report.reviewedAt!)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        if (report.reviewStatus == 'rejected')
                          _detailRow(
                            'سبب الرفض',
                            report.rejectionReason?.trim().isNotEmpty == true
                                ? report.rejectionReason!
                                : 'لم يُسجّل سبب الرفض',
                          ),
                        const SizedBox(height: 12),
                        Text(
                          report.description.isEmpty
                              ? 'لا يوجد وصف للبلاغ.'
                              : report.description,
                        ),
                        if (CityRuntime.edits) ...[
                          const SizedBox(height: 12),
                          CityReportOperationsPanel(
                            key: ValueKey('action-${report.reportId}'),
                            reportId: report.reportId,
                            report: report,
                            isEmployee: _isEmployee,
                            service: _reportService,
                            onChanged: _refreshReport,
                            part: ReportOperationsPart.action,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),

            if (_isEmployee && report.hasLegacyOperationalStatus)
              _reportSection('بلاغ سابق', Icons.history, [
                const Text('الحالة المسجلة محفوظة دون افتراض قرار اعتماد.'),
                if (report.normalizedStatus == 'resolved' &&
                    report.resolvedAt == null)
                  const Text('تاريخ الإنجاز غير متوفر.'),
              ]),
            _reportSection('المراجعة والتصنيف', Icons.fact_check_outlined, [
              ReportCategoryComparison(
                aiPrediction: report.aiPredictedCategory,
                aiConfidence: report.aiConfidence,
                citizenSelection: report.citizenSelectedCategory,
                officialCategory: report.officialCategory,
                legacyCategory: report.category,
              ),

              if (_isEmployee && awaitingReview && CityRuntime.review)
                ComplaintReviewForm(
                  key: ValueKey('review-${report.reportId}'),
                  reviewStatus: report.reviewStatus ?? 'awaiting_review',
                  complaintStatus: report.status,
                  initialCategory: report.officialCategory,
                  initialPriority: report.priority,
                  isPreview: false,
                  onSubmit: (draft) => _submitDecision(report.reportId, draft),
                ),
              if (_isEmployee && awaitingReview && !CityRuntime.review)
                const Text('حفظ قرارات المراجعة غير مفعّل في هذه النسخة.'),
              if (_isEmployee &&
                  !report.hasLegacyOperationalStatus &&
                  ((!CityRuntime.city && report.reviewStatus != 'rejected') ||
                      (report.reviewStatus == 'approved' &&
                          CityRuntime.edits))) ...[
                Text(
                  CityRuntime.edits
                      ? 'تعديل التصنيف أو الأولوية'
                      : 'تعديل الأولوية',
                ),
                EmployeeReportEditingPanel(
                  key: ValueKey(
                    'atomic-${report.reportId}-${report.priority}-${report.officialCategory}',
                  ),
                  initialCategory: report.officialCategory ?? '',
                  initialPriority: report.priority,
                  allowCategoryEditing: false,
                  onSave: _savePriority,
                ),
                if (CityRuntime.edits)
                  OfficialCategoryEditor(
                    key: ValueKey('atomic-category-${report.reportId}'),
                    initialCategory: report.officialCategory,
                    categories: ReportService.allowedCategories.toList(),
                    isPreview: false,
                    onCategoryChanged: _saveOfficialCategory,
                  ),
              ],
              const SizedBox(height: 24),
            ], initiallyExpanded: _isEmployee && awaitingReview),
            if (CityRuntime.edits)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: CityReportOperationsPanel(
                    key: ValueKey('timeline-${report.reportId}'),
                    reportId: report.reportId,
                    report: report,
                    isEmployee: _isEmployee,
                    service: _reportService,
                    onChanged: _refreshReport,
                    part: ReportOperationsPart.timeline,
                  ),
                ),
              ),
            if (CityRuntime.corrections)
              Directionality(
                textDirection: TextDirection.rtl,
                child: _reportSection(
                  'طلبات التصحيح',
                  Icons.rate_review_outlined,
                  [
                    CityCorrectionRequestsPanel(
                      key: ValueKey('corrections-${report.reportId}'),
                      reportId: report.reportId,
                      report: report,
                      isEmployee: _isEmployee,
                      service: _reportService,
                      onReportChanged: _refreshReport,
                    ),
                  ],
                  subtitle: _isEmployee
                      ? 'مراجعة طلبات المواطنين'
                      : 'طلب تصحيح المعلومات',
                  initiallyExpanded: !_isEmployee,
                ),
              ),

            if (CityRuntime.edits && _isEmployee)
              _reportSection('ملاحظات الموظفين', Icons.sticky_note_2_outlined, [
                CityReportOperationsPanel(
                  key: ValueKey('notes-${report.reportId}'),
                  reportId: report.reportId,
                  report: report,
                  isEmployee: true,
                  service: _reportService,
                  onChanged: _refreshReport,
                  part: ReportOperationsPart.notes,
                ),
              ], subtitle: 'ملاحظات داخلية'),
            _reportSection('تفاصيل الموقع', Icons.location_on_outlined, [
              ReportGeographicDetails(report: report),
              if (_isEmployee) ...[
                if (CityRuntime.location) ...[
                  if (report.reviewStatus == 'approved' &&
                      !report.hasOfficialLocation)
                    LocationCorrectionForm(
                      key: ValueKey('location-${report.reportId}'),
                      originalLatitude: report.latitude,
                      originalLongitude: report.longitude,
                      isPreview: false,
                      onSubmit: (draft) => _submitLocationCorrection(
                        widget.reportId,
                        report,
                        draft,
                      ),
                    ),
                  if (report.reviewStatus != 'approved')
                    const Text('يتطلب اقتراح موقع جديد بلاغًا مقبولًا.'),
                  if (report.hasOfficialLocation)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'تم تصحيح الموقع مع الاحتفاظ بالإحداثيات الأصلية.',
                      ),
                    ),

                  LocationProposalsPanel(
                    key: ValueKey('location-proposals-${report.reportId}'),
                    watch: () =>
                        _reportService.watchLocationProposals(report.reportId),
                    onValidate:
                        _reportService.trustedLocationEnabled &&
                            !report.hasOfficialLocation &&
                            report.reviewStatus == 'approved'
                        ? (proposalId) async {
                            if (!_isEmployee ||
                                widget.reportId != report.reportId) {
                              throw StateError(
                                'Location operation unavailable.',
                              );
                            }
                            await _performReportUpdate(() async {
                              await _reportService.validateLocationCorrection(
                                reportId: report.reportId,
                                proposalId: proposalId,
                              );
                            });
                          }
                        : null,
                    onApply:
                        _reportService.trustedLocationEnabled &&
                            !report.hasOfficialLocation &&
                            report.reviewStatus == 'approved'
                        ? (proposalId) async {
                            if (!_isEmployee ||
                                widget.reportId != report.reportId) {
                              throw StateError(
                                'Location operation unavailable.',
                              );
                            }
                            await _performReportUpdate(() async {
                              await _reportService.applyLocationCorrection(
                                reportId: report.reportId,
                                proposalId: proposalId,
                              );
                              _refreshReport(report.reportId);
                            });
                          }
                        : null,
                  ),
                  const SizedBox(height: 16),
                ],
              ],
            ], subtitle: location.isEmpty ? 'GPS coordinates' : location),
            if (CityRuntime.edits && _isEmployee)
              _reportSection('سجل التعديلات', Icons.history, [
                CityAuditHistoryPanel(
                  key: ValueKey('audit-${report.reportId}'),
                  load: () =>
                      _reportService.loadReportAuditHistory(report.reportId),
                ),
              ], subtitle: 'التغييرات والقرارات المسجّلة'),
          ],
        ),
      ),
    );
  }

  final Map<String, PageStorageBucket> _sectionStorage = {};

  Widget _reportSection(
    String title,
    IconData icon,
    List<Widget> children, {
    bool initiallyExpanded = false,
    String? subtitle,
  }) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey('${widget.reportId}-$title'),
      leading: Icon(icon),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle),
      initiallyExpanded: initiallyExpanded,
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: [
        PageStorage(
          bucket: _sectionStorage.putIfAbsent(
            '${widget.reportId}-$title',
            PageStorageBucket.new,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('تفاصيل البلاغ'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'تحديث البلاغ',
            onPressed: _isUpdatingReport
                ? null
                : () {
                    _refreshReport(widget.reportId);
                  },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: FutureBuilder<ReportModel?>(
        future: _reportFuture,
        builder: (context, snapshot) {
          // Loading state.
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }

          // Error state.
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'تعذر تحميل تفاصيل البلاغ. تحقق من الاتصال وصلاحية الحساب.',
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () {
                      _refreshReport(widget.reportId);
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            );
          }

          final report = snapshot.data;

          // Empty state.
          if (report == null) {
            return const Center(child: Text('البلاغ غير موجود.'));
          }

          return ListenableBuilder(
            listenable: roleService,
            builder: (context, child) {
              final viewer = roleService.getCurrentUser();
              if (!_sameSession ||
                  viewer == null ||
                  (!_isEmployee && viewer.id != report.citizenId)) {
                return const Center(
                  child: Text('ليس لديك صلاحية لعرض البلاغ.'),
                );
              }
              return AbsorbPointer(
                absorbing: _isUpdatingReport,
                child: _buildReportDetails(report),
              );
            },
          );
        },
      ),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  final bool failed;
  const _ImageFallback({this.failed = false});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(16),
    child: Column(
      children: [
        Icon(
          failed
              ? Icons.broken_image_outlined
              : Icons.image_not_supported_outlined,
        ),
        Text(
          failed
              ? 'تعذّر تحميل الصورة. حدّث البلاغ لإعادة المحاولة.'
              : 'لا توجد صورة مرفقة',
        ),
      ],
    ),
  );
}

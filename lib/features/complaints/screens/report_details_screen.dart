import 'package:flutter/material.dart';

import '../../../core/config/city_runtime.dart';

import '../../../app/router.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';
import '../../../models/user_role.dart';

import '../logic/complaint_review_draft.dart';
import '../widgets/complaint_review_form.dart';
import '../widgets/location_correction_form.dart';
import '../widgets/location_proposals_panel.dart';
import '../widgets/city_report_operations_panel.dart';
import '../widgets/city_audit_history_panel.dart';
import '../widgets/city_correction_requests_panel.dart';
import '../widgets/report_geographic_details.dart';
import '../widgets/report_card.dart';
import '../widgets/employee_report_editing_panel.dart';
import '../widgets/employee_report_review_panel.dart';
import '../widgets/official_category_editor.dart';
import '../widgets/report_category_comparison.dart';

class ReportDetailsScreen extends StatefulWidget {
  final String reportId;

  const ReportDetailsScreen({super.key, required this.reportId});

  @override
  State<ReportDetailsScreen> createState() => _ReportDetailsScreenState();
}

class _ReportDetailsScreenState extends State<ReportDetailsScreen> {
  final ReportService _reportService = ReportService();

  // Keep classification writes disabled by default.
  static const bool _enableClassificationWrites =
      CityRuntime.classificationWritesEnabled;
  String? _previewReviewStatus;
  String? _previewOfficialCategory;
  ComplaintReviewDraft? _week4ReviewDraft;
  ComplaintLocationCorrectionDraft? _locationDraft;

  // Opt-in local preview; keep the Week 3 flow available until integration.
  static const bool _week4ReviewPreview =
      CityRuntime.week4ReviewPreview;

  static const bool _atomicReviewPreview = CityRuntime.review;

  static const bool _locationProposalsPreview = CityRuntime.location;

  static const bool _atomicEditsPreview = CityRuntime.edits;
  static const bool _correctionPreview = CityRuntime.corrections;

  bool _isUpdatingReport = false;

  late Future<ReportModel?> _reportFuture;

  bool get _isEmployee => roleService.getCurrentUserRole() == UserRole.employee;

  @override
  void initState() {
    super.initState();

    _reportFuture = _reportService.getReportById(widget.reportId);
  }

  @override
  void didUpdateWidget(covariant ReportDetailsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (oldWidget.reportId != widget.reportId) {
      _previewReviewStatus = null;
      _previewOfficialCategory = null;
      _week4ReviewDraft = null;
      _locationDraft = null;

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
    if (!_isEmployee) {
      throw StateError('Only employees can update reports.');
    }

    if (_isUpdatingReport) {
      throw StateError('Another report update is in progress.');
    }

    _isUpdatingReport = true;

    try {
      await operation();
    } finally {
      _isUpdatingReport = false;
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
    if (!_isEmployee) {
      throw StateError('Only employees can update official categories.');
    }

    // Preserve preview behavior until integration is enabled.
    if (!_enableClassificationWrites && !_atomicEditsPreview) {
      if (!mounted) return;

      setState(() {
        _previewOfficialCategory = category;
      });

      return;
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

  // Save employee review decision.
  Future<void> _saveReviewStatus(String reviewStatus) async {
    if (!_isEmployee) {
      throw StateError('Only employees can review reports.');
    }

    // Preserve preview behavior until integration is enabled.
    if (!_enableClassificationWrites) {
      if (!mounted) return;

      setState(() {
        _previewReviewStatus = reviewStatus;
      });

      return;
    }

    final reportId = widget.reportId;

    await _performReportUpdate(() async {
      await _reportService.updateReviewStatus(
        reportId: reportId,
        reviewStatus: reviewStatus,
      );

      _refreshReport(reportId);
    });
  }

  // Local-only Week 4 decision. Never invokes a database write.
  Future<void> _previewWeek4Decision(
    String reportId,
    ComplaintReviewDraft draft,
  ) async {
    if (!_isEmployee ||
        !_week4ReviewPreview ||
        !mounted ||
        widget.reportId != reportId ||
        _isUpdatingReport ||
        _week4ReviewDraft != null) {
      throw StateError('Review preview unavailable.');
    }
    final errors = draft.validate();
    if (errors.isNotEmpty) throw ArgumentError(errors.join('\n'));
    setState(() => _week4ReviewDraft = draft);
  }

  Future<void> _submitWeek4Decision(
    String reportId,
    ComplaintReviewDraft draft,
  ) async {
    if (!_atomicReviewPreview) {
      await _previewWeek4Decision(reportId, draft);
      return;
    }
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
    if (!_locationProposalsPreview) {
      await _previewLocationCorrection(report, draft);
      return;
    }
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
    });
  }

  Future<void> _previewLocationCorrection(
    ReportModel report,
    ComplaintLocationCorrectionDraft draft,
  ) async {
    if (!mounted ||
        !_isEmployee ||
        !_week4ReviewPreview ||
        widget.reportId != report.reportId ||
        _isUpdatingReport) {
      throw StateError('Location correction unavailable.');
    }
    final errors = draft.validate();
    if (draft.latitude == report.latitude &&
        draft.longitude == report.longitude) {
      errors.add('Change at least one coordinate.');
    }
    if (errors.isNotEmpty) throw ArgumentError(errors.join('\n'));
    setState(() => _locationDraft = draft);
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year}';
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
    final officialCategory = _enableClassificationWrites
        ? report.officialCategory
        : _previewOfficialCategory ?? report.officialCategory;
    final reviewStatus = _enableClassificationWrites
        ? report.reviewStatus ?? 'pending'
        : _previewReviewStatus ?? report.reviewStatus ?? 'pending';
    final hasClassificationData =
        report.aiPredictedCategory != null ||
        report.citizenSelectedCategory != null ||
        report.officialCategory != null;
    final awaitingReview = report.isAwaitingReview;
    final status = _atomicReviewPreview
        ? report.effectiveDisplayStatus
        : report.reviewStatus == 'rejected'
            ? 'rejected'
            : report.status;
    final location = [
      report.cityName,
      report.areaName,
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
                      imageUrl,
                      height: 200,
                      fit: BoxFit.cover,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox(
                            height: 80,
                            child: Center(child: Text('Unable to load image')),
                          ),
                    ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          reportLabel(
                            report.officialCategory ?? report.category,
                          ),
                          style: theme.textTheme.headlineSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Report #${report.reportId}',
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
                          'Submitted: ${_formatDate(report.createdAt)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        if (report.reviewedAt != null)
                          Text(
                            'Reviewed: ${_formatDate(report.reviewedAt!)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        if (report.reviewStatus == 'rejected' &&
                            report.rejectionReason != null)
                          _detailRow(
                            'Rejection reason',
                            report.rejectionReason!,
                          ),
                        const SizedBox(height: 12),
                        Text(
                          report.description.isEmpty
                              ? 'No description provided.'
                              : report.description,
                        ),
                        if (_atomicEditsPreview) ...[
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
              _reportSection(
                'Historical complaint',
                Icons.history,
                [
                  const Text(
                    'This complaint predates the current review workflow. '
                    'Its recorded status has been preserved. '
                    'No approval decision has been inferred.',
                  ),
                  const SizedBox(height: 8),
                  Text('Recorded category: ${report.displayCategory}'),
                  if (report.status == 'resolved' &&
                      report.resolvedAt == null)
                    const Text('Resolution date unavailable.'),
                ],
              ),
            if (_isEmployee && awaitingReview)
              _reportSection(
                'Review and classification',
                Icons.fact_check_outlined,
                [
                  // 1. AI category comparison.
                  ReportCategoryComparison(
                    aiPrediction: report.aiPredictedCategory,
                    citizenSelection: report.citizenSelectedCategory,
                    officialCategory: report.officialCategory,
                    legacyCategory: report.category,
                  ),

                  if (!hasClassificationData)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'The report currently contains a legacy category. '
                        'AI prediction, citizen selection, and official '
                        'category will appear when their separate '
                        'values are available.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ),

                  const SizedBox(height: 16),

                  if (_week4ReviewPreview || _atomicReviewPreview) ...[
                    if (_atomicReviewPreview)
                      const Text(
                        'Review decisions are recorded in the audit history.',
                      ),
                    ComplaintReviewForm(
                      key: ValueKey('week4-review-${report.reportId}'),
                      reviewStatus:
                          _week4ReviewDraft?.decision ??
                          report.reviewStatus ??
                          'awaiting_review',
                      complaintStatus: report.status,
                      initialCategory: report.officialCategory,
                      initialPriority: report.priority,
                      isPreview: !_atomicReviewPreview,
                      onSubmit: (draft) =>
                          _submitWeek4Decision(widget.reportId, draft),
                    ),
                    if (_week4ReviewDraft case final draft?)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              const Text('Local review preview — not saved'),
                              _detailRow('Decision', draft.decision),
                              if (draft.officialCategory != null)
                                _detailRow(
                                  'Proposed category',
                                  draft.officialCategory!,
                                ),
                              if (draft.priority != null)
                                _detailRow(
                                  'Proposed priority',
                                  draft.priority!,
                                ),
                              if (draft.rejectionReason != null)
                                _detailRow(
                                  'Rejection reason',
                                  draft.rejectionReason!,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ] else ...[
                    // 2. Actual Firebase priority editing.
                    EmployeeReportEditingPanel(
                      key: ValueKey('${report.reportId}-${report.priority}'),
                      initialCategory:
                          report.officialCategory ?? report.category,
                      initialPriority: report.priority,
                      allowCategoryEditing: false,
                      onSave: _savePriority,
                    ),

                    const SizedBox(height: 16),

                    // 3. Official category correction.
                    OfficialCategoryEditor(
                      key: ValueKey('category-${report.reportId}'),
                      initialCategory: officialCategory,
                      categories: ReportService.allowedCategories.toList(),
                      isPreview: !_enableClassificationWrites,
                      onCategoryChanged: _saveOfficialCategory,
                    ),

                    if (!_enableClassificationWrites &&
                        _previewOfficialCategory != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          'Confirmed locally: $_previewOfficialCategory',
                          style: const TextStyle(
                            color: Colors.orange,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),

                    // 4. Preview warning.
                    if (!_enableClassificationWrites)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'Preview only - Review decisions are not '
                          'saved to Firebase.',
                          style: TextStyle(color: Colors.orange),
                        ),
                      ),

                    const SizedBox(height: 8),

                    // 5. Employee review.
                    EmployeeReportReviewPanel(
                      key: ValueKey('review-${report.reportId}'),
                      initialReviewStatus: reviewStatus,
                      isPreview: !_enableClassificationWrites,
                      onReview: _saveReviewStatus,
                    ),
                  ],
                  if (_atomicEditsPreview &&
                      (_atomicReviewPreview || _week4ReviewPreview) &&
                      report.reviewStatus == 'approved') ...[
                    const Text('Update classification or priority'),
                    EmployeeReportEditingPanel(
                      key: ValueKey(
                        'atomic-${report.reportId}-${report.priority}-${report.officialCategory}',
                      ),
                      initialCategory:
                          report.officialCategory ?? report.category,
                      initialPriority: report.priority,
                      allowCategoryEditing: false,
                      onSave: _savePriority,
                    ),
                    OfficialCategoryEditor(
                      key: ValueKey('atomic-category-${report.reportId}'),
                      initialCategory: report.officialCategory,
                      categories: ReportService.allowedCategories.toList(),
                      isPreview: false,
                      onCategoryChanged: _saveOfficialCategory,
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
                initiallyExpanded: true,
              ),
            if (_atomicEditsPreview)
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
            if (_isEmployee &&
                !awaitingReview &&
                !report.hasLegacyOperationalStatus)
              _reportSection(
                'Review and classification',
                Icons.fact_check_outlined,
                [
                  // 1. AI category comparison.
                  ReportCategoryComparison(
                    aiPrediction: report.aiPredictedCategory,
                    citizenSelection: report.citizenSelectedCategory,
                    officialCategory: report.officialCategory,
                    legacyCategory: report.category,
                  ),

                  if (!hasClassificationData)
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text(
                        'The report currently contains a legacy category. '
                        'AI prediction, citizen selection, and official '
                        'category will appear when their separate '
                        'values are available.',
                        style: TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                    ),

                  const SizedBox(height: 16),

                  if (_week4ReviewPreview || _atomicReviewPreview) ...[
                    if (_atomicReviewPreview)
                      const Text(
                        'Review decisions are recorded in the audit history.',
                      ),
                    ComplaintReviewForm(
                      key: ValueKey('week4-review-${report.reportId}'),
                      reviewStatus:
                          _week4ReviewDraft?.decision ??
                          report.reviewStatus ??
                          'awaiting_review',
                      complaintStatus: report.status,
                      initialCategory: report.officialCategory,
                      initialPriority: report.priority,
                      isPreview: !_atomicReviewPreview,
                      onSubmit: (draft) =>
                          _submitWeek4Decision(widget.reportId, draft),
                    ),
                    if (_week4ReviewDraft case final draft?)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            children: [
                              const Text('Local review preview — not saved'),
                              _detailRow('Decision', draft.decision),
                              if (draft.officialCategory != null)
                                _detailRow(
                                  'Proposed category',
                                  draft.officialCategory!,
                                ),
                              if (draft.priority != null)
                                _detailRow(
                                  'Proposed priority',
                                  draft.priority!,
                                ),
                              if (draft.rejectionReason != null)
                                _detailRow(
                                  'Rejection reason',
                                  draft.rejectionReason!,
                                ),
                            ],
                          ),
                        ),
                      ),
                  ] else ...[
                    // 2. Actual Firebase priority editing.
                    EmployeeReportEditingPanel(
                      key: ValueKey('${report.reportId}-${report.priority}'),
                      initialCategory:
                          report.officialCategory ?? report.category,
                      initialPriority: report.priority,
                      allowCategoryEditing: false,
                      onSave: _savePriority,
                    ),

                    const SizedBox(height: 16),

                    // 3. Official category correction.
                    OfficialCategoryEditor(
                      key: ValueKey('category-${report.reportId}'),
                      initialCategory: officialCategory,
                      categories: ReportService.allowedCategories.toList(),
                      isPreview: !_enableClassificationWrites,
                      onCategoryChanged: _saveOfficialCategory,
                    ),

                    if (!_enableClassificationWrites &&
                        _previewOfficialCategory != null)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Text(
                          'Confirmed locally: $_previewOfficialCategory',
                          style: const TextStyle(
                            color: Colors.orange,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),

                    // 4. Preview warning.
                    if (!_enableClassificationWrites)
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          'Preview only - Review decisions are not '
                          'saved to Firebase.',
                          style: TextStyle(color: Colors.orange),
                        ),
                      ),

                    const SizedBox(height: 8),

                    // 5. Employee review.
                    EmployeeReportReviewPanel(
                      key: ValueKey('review-${report.reportId}'),
                      initialReviewStatus: reviewStatus,
                      isPreview: !_enableClassificationWrites,
                      onReview: _saveReviewStatus,
                    ),
                  ],
                  if (_atomicEditsPreview &&
                      (_atomicReviewPreview || _week4ReviewPreview) &&
                      report.reviewStatus == 'approved') ...[
                    const Text('Update classification or priority'),
                    EmployeeReportEditingPanel(
                      key: ValueKey(
                        'atomic-${report.reportId}-${report.priority}-${report.officialCategory}',
                      ),
                      initialCategory:
                          report.officialCategory ?? report.category,
                      initialPriority: report.priority,
                      allowCategoryEditing: false,
                      onSave: _savePriority,
                    ),
                    OfficialCategoryEditor(
                      key: ValueKey('atomic-category-${report.reportId}'),
                      initialCategory: report.officialCategory,
                      categories: ReportService.allowedCategories.toList(),
                      isPreview: false,
                      onCategoryChanged: _saveOfficialCategory,
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
                subtitle: 'Category and priority',
              ),

            // Week 4 - Member 1: Arabic correction requests.
            if (_correctionPreview)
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

            if (_atomicEditsPreview && _isEmployee)
              _reportSection('Employee notes', Icons.sticky_note_2_outlined, [
                CityReportOperationsPanel(
                  key: ValueKey('notes-${report.reportId}'),
                  reportId: report.reportId,
                  report: report,
                  isEmployee: true,
                  service: _reportService,
                  onChanged: _refreshReport,
                  part: ReportOperationsPart.notes,
                ),
              ], subtitle: 'Internal notes'),
            _reportSection('Location details', Icons.location_on_outlined, [
              ReportGeographicDetails(report: report),
              if (_isEmployee) ...[
                if (_week4ReviewPreview || _locationProposalsPreview) ...[
                  if ((!_locationProposalsPreview ||
                          report.reviewStatus == 'approved') &&
                      !report.hasOfficialLocation)
                    LocationCorrectionForm(
                      key: ValueKey('location-${report.reportId}'),
                      originalLatitude: report.latitude,
                      originalLongitude: report.longitude,
                      isPreview: !_locationProposalsPreview,
                      onSubmit: (draft) => _submitLocationCorrection(
                        widget.reportId,
                        report,
                        draft,
                      ),
                    ),
                  if (_locationProposalsPreview &&
                      report.reviewStatus != 'approved')
                    const Text(
                      'Location proposals require an approved complaint.',
                    ),
                  if (report.hasOfficialLocation)
                    const Padding(
                      padding: EdgeInsets.all(12),
                      child: Text(
                        'An official location correction has already been applied. '
                        'The original GPS remains unchanged.',
                      ),
                    ),
                  if (_locationProposalsPreview)
                    LocationProposalsPanel(
                      key: ValueKey('location-proposals-${report.reportId}'),
                      watch: () => _reportService.watchLocationProposals(
                        report.reportId,
                      ),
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
                              await _reportService.validateLocationCorrection(
                                reportId: report.reportId,
                                proposalId: proposalId,
                              );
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
                              await _reportService.applyLocationCorrection(
                                reportId: report.reportId,
                                proposalId: proposalId,
                              );
                              _refreshReport(report.reportId);
                            }
                          : null,
                    ),
                  if (_locationDraft case final correction?)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            const Text('Proposed location — not saved'),
                            _detailRow(
                              'Latitude',
                              correction.latitude.toString(),
                            ),
                            _detailRow(
                              'Longitude',
                              correction.longitude.toString(),
                            ),
                            _detailRow('Reason', correction.reason),
                          ],
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                ],
              ],
            ], subtitle: location.isEmpty ? 'GPS coordinates' : location),
            if (_atomicEditsPreview && _isEmployee)
              _reportSection('Audit history', Icons.history, [
                CityAuditHistoryPanel(
                  key: ValueKey('audit-${report.reportId}'),
                  load: () =>
                      _reportService.loadReportAuditHistory(report.reportId),
                ),
              ], subtitle: 'Recorded changes and decisions'),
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
        title: const Text('Report Details'),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: 'Refresh report',
            onPressed: () {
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
                  const Text('Unable to load report details.'),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    onPressed: () {
                      _refreshReport(widget.reportId);
                    },
                    icon: const Icon(Icons.refresh),
                    label: const Text('Retry'),
                  ),
                ],
              ),
            );
          }

          final report = snapshot.data;

          // Empty state.
          if (report == null) {
            return const Center(child: Text('Report not found.'));
          }

          return _buildReportDetails(report);
        },
      ),
    );
  }
}

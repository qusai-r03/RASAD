import 'package:flutter/material.dart';

import '../../../app/router.dart';
import '../../../core/services/report_service.dart';
import '../../../models/report_model.dart';
import '../../../models/user_role.dart';

import '../logic/complaint_review_draft.dart';
import '../widgets/complaint_review_form.dart';
import '../widgets/location_correction_form.dart';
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
  static const bool _useFirebaseEmulators = bool.fromEnvironment(
    'USE_FIREBASE_EMULATORS',
    defaultValue: false,
  );

  static const bool _classificationWritesRequested = bool.fromEnvironment(
    'ENABLE_CLASSIFICATION_WRITES',
    defaultValue: false,
  );

  static const bool _enableClassificationWrites =
      _useFirebaseEmulators && _classificationWritesRequested;
  String? _previewReviewStatus;
  String? _previewOfficialCategory;
  ComplaintReviewDraft? _week4ReviewDraft;
  ComplaintLocationCorrectionDraft? _locationDraft;

  // Opt-in local preview; keep the Week 3 flow available until integration.
  static const bool _week4ReviewPreview = bool.fromEnvironment(
    'ENABLE_WEEK4_REVIEW_PREVIEW',
    defaultValue: false,
  );

  static const bool _atomicReviewPreview = _useFirebaseEmulators &&
      bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_CITY_OPERATIONS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_ATOMIC_REVIEW_PREVIEW');

  static const bool _locationProposalsPreview = _useFirebaseEmulators &&
      bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_CITY_OPERATIONS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_LOCATION_PROPOSALS_PREVIEW');

  static const bool _atomicEditsPreview = _useFirebaseEmulators &&
      bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_CITY_OPERATIONS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_ATOMIC_EDITS_PREVIEW');
  static const bool _correctionPreview = _useFirebaseEmulators &&
      bool.fromEnvironment('ENABLE_CITY_REPORTS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_CITY_OPERATIONS_PREVIEW') &&
      bool.fromEnvironment('ENABLE_CORRECTION_DECISIONS_PREVIEW');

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
    if (!_isEmployee || !_week4ReviewPreview || !mounted ||
        widget.reportId != reportId || _isUpdatingReport ||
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
        officialCategory: draft.decision == 'approved' ? draft.officialCategory : null,
        priority: draft.decision == 'approved' ? draft.priority : null,
        rejectionReason: draft.decision == 'rejected' ? draft.rejectionReason : null,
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
    if (!mounted || widget.reportId != reportId || !_isEmployee ||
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
    if (!mounted || !_isEmployee || !_week4ReviewPreview ||
        widget.reportId != report.reportId || _isUpdatingReport) {
      throw StateError('Location correction unavailable.');
    }
    final errors = draft.validate();
    if (draft.latitude == report.latitude && draft.longitude == report.longitude) {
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

    return Center(child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 840),
      child: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Report image.
        if (imageUrl != null && imageUrl.trim().isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.network(
              imageUrl,
              height: 220,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) {
                return const SizedBox(
                  height: 120,
                  child: Center(child: Text('Unable to load image')),
                );
              },
            ),
          ),

        const SizedBox(height: 20),

        // Report ID.
        Text(
          reportLabel(report.officialCategory ?? report.category),
          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
        ),

        const SizedBox(height: 6),
        Text('Report #${report.reportId}', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: ReportStatusBadge(status:
          report.reviewStatus == 'rejected' ? 'rejected' :
          _atomicReviewPreview && report.reviewStatus != 'approved' ? 'awaiting_review' : report.status)),
        const SizedBox(height: 12),

        // Basic report information.
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                _detailRow(
                  'Category',
                  report.officialCategory ?? report.category,
                ),
                _detailRow('Status', reportLabel(report.status)),
                if (_isEmployee || _atomicReviewPreview)
                  _detailRow('Review status', reportLabel(report.reviewStatus ?? 'awaiting_review')),
                if (report.reviewStatus == 'rejected' && report.rejectionReason != null)
                  _detailRow('Rejection reason', report.rejectionReason!),
                if (report.reviewedAt != null)
                  _detailRow('Reviewed', _formatDate(report.reviewedAt!)),
                _detailRow('Priority', reportLabel(report.priority)),
                _detailRow('Created', _formatDate(report.createdAt)),
                _detailRow('Description', report.description),
              ],
            ),
          ),
        ),

        const SizedBox(height: 16),

        if (report.reviewStatus != 'approved') ...[
        if (_isEmployee)
        _reportSection('Review and classification', Icons.fact_check_outlined, [
          // 1. AI category comparison.
          ReportCategoryComparison(
            aiPrediction: report.aiPredictedCategory,
            citizenSelection: report.citizenSelectedCategory,
            officialCategory: report.officialCategory,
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
              const Text('Demo emulator — review saves atomically with audit history.'),
            ComplaintReviewForm(
              key: ValueKey('week4-review-${report.reportId}'),
              reviewStatus: _week4ReviewDraft?.decision ?? report.reviewStatus ?? 'awaiting_review',
              complaintStatus: report.status,
              initialCategory: report.officialCategory,
              initialPriority: report.priority,
              isPreview: !_atomicReviewPreview,
              onSubmit: (draft) => _submitWeek4Decision(widget.reportId, draft),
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
                        _detailRow('Proposed category', draft.officialCategory!),
                      if (draft.priority != null)
                        _detailRow('Proposed priority', draft.priority!),
                      if (draft.rejectionReason != null)
                        _detailRow('Rejection reason', draft.rejectionReason!),
                    ],
                  ),
                ),
              ),
          ] else ...[
          // 2. Actual Firebase priority editing.
          EmployeeReportEditingPanel(
            key: ValueKey('${report.reportId}-${report.priority}'),
            initialCategory: report.officialCategory ?? report.category,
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

          if (!_enableClassificationWrites && _previewOfficialCategory != null)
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
          if (_atomicEditsPreview && (_atomicReviewPreview || _week4ReviewPreview) &&
              report.reviewStatus == 'approved') ...[
            const Text('Demo — audited edits'),
            EmployeeReportEditingPanel(
              key: ValueKey('atomic-${report.reportId}-${report.priority}-${report.officialCategory}'),
              initialCategory: report.officialCategory ?? report.category,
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
        ], initiallyExpanded: true),
        ],
        if (_atomicEditsPreview)
        _reportSection('Complaint progress', Icons.task_alt, [
        if (_atomicEditsPreview)
          CityReportOperationsPanel(
            key: ValueKey('operations-${widget.reportId}'),
            reportId: widget.reportId, report: report,
            isEmployee: _isEmployee, service: _reportService,
            onChanged: _refreshReport,
          ),

        ], initiallyExpanded: true),
        if (report.reviewStatus == 'approved') ...[
        if (_isEmployee)
        _reportSection('Review and classification', Icons.fact_check_outlined, [
          // 1. AI category comparison.
          ReportCategoryComparison(
            aiPrediction: report.aiPredictedCategory,
            citizenSelection: report.citizenSelectedCategory,
            officialCategory: report.officialCategory,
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
              const Text('Demo emulator — review saves atomically with audit history.'),
            ComplaintReviewForm(
              key: ValueKey('week4-review-${report.reportId}'),
              reviewStatus: _week4ReviewDraft?.decision ?? report.reviewStatus ?? 'awaiting_review',
              complaintStatus: report.status,
              initialCategory: report.officialCategory,
              initialPriority: report.priority,
              isPreview: !_atomicReviewPreview,
              onSubmit: (draft) => _submitWeek4Decision(widget.reportId, draft),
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
                        _detailRow('Proposed category', draft.officialCategory!),
                      if (draft.priority != null)
                        _detailRow('Proposed priority', draft.priority!),
                      if (draft.rejectionReason != null)
                        _detailRow('Rejection reason', draft.rejectionReason!),
                    ],
                  ),
                ),
              ),
          ] else ...[
          // 2. Actual Firebase priority editing.
          EmployeeReportEditingPanel(
            key: ValueKey('${report.reportId}-${report.priority}'),
            initialCategory: report.officialCategory ?? report.category,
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

          if (!_enableClassificationWrites && _previewOfficialCategory != null)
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
          if (_atomicEditsPreview && (_atomicReviewPreview || _week4ReviewPreview) &&
              report.reviewStatus == 'approved') ...[
            const Text('Demo — audited edits'),
            EmployeeReportEditingPanel(
              key: ValueKey('atomic-${report.reportId}-${report.priority}-${report.officialCategory}'),
              initialCategory: report.officialCategory ?? report.category,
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
        ], initiallyExpanded: true),
        ],
        if (_correctionPreview)
        _reportSection('Correction requests', Icons.rate_review_outlined, [
        if (_correctionPreview)
          CityCorrectionRequestsPanel(
            key: ValueKey('corrections-${widget.reportId}'),
            reportId: widget.reportId,
            report: report,
            isEmployee: _isEmployee,
            service: _reportService,
            onReportChanged: _refreshReport,
          ),

        ], initiallyExpanded: true),
        _reportSection('Location and GPS', Icons.location_on_outlined, [
        ReportGeographicDetails(report: report),
        if (_isEmployee) ...[
          if (_week4ReviewPreview || _locationProposalsPreview) ...[
            if (!_locationProposalsPreview || report.reviewStatus == 'approved')
            LocationCorrectionForm(
              key: ValueKey('location-${report.reportId}'),
              originalLatitude: report.latitude,
              originalLongitude: report.longitude,
              isPreview: !_locationProposalsPreview,
              onSubmit: (draft) => _submitLocationCorrection(widget.reportId, report, draft),
            ),
            if (_locationProposalsPreview && report.reviewStatus != 'approved')
              const Text('Location proposals require an approved complaint.'),
            if (_locationDraft case final correction?)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      const Text('Proposed location — not saved'),
                      _detailRow('Latitude', correction.latitude.toString()),
                      _detailRow('Longitude', correction.longitude.toString()),
                      _detailRow('Reason', correction.reason),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 16),
          ],

        ],
        ], initiallyExpanded: false),
        if (_atomicEditsPreview && _isEmployee)
        _reportSection('Internal audit history', Icons.history, [
        if (_atomicEditsPreview && _isEmployee)
          CityAuditHistoryPanel(
            key: ValueKey('audit-${widget.reportId}'),
            load: () => _reportService.loadReportAuditHistory(widget.reportId),
          ),
        ], initiallyExpanded: false),
      ],
    )));
  }

  Widget _reportSection(String title, IconData icon, List<Widget> children,
      {bool initiallyExpanded = false}) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: ExpansionTile(
      key: PageStorageKey('${widget.reportId}-$title'),
      leading: Icon(icon), title: Text(title), initiallyExpanded: initiallyExpanded,
      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      children: children,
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

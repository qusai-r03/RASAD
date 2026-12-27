import '../../../core/l10n/ui_language.dart';

import 'package:flutter/material.dart';

import '../../../models/report_categories.dart';

class ReportCategoryComparison extends StatelessWidget {
  final String? aiPrediction;
  final double? aiConfidence;
  final String? citizenSelection;
  final String? officialCategory;
  final String? legacyCategory;

  const ReportCategoryComparison({
    super.key,
    this.aiPrediction,
    this.aiConfidence,
    this.citizenSelection,
    this.officialCategory,
    this.legacyCategory,
  });

  String? _confidenceLabel(BuildContext context) {
    final confidence = aiConfidence;
    final prediction = aiPrediction?.trim();

    if (prediction == null ||
        prediction.isEmpty ||
        !ReportCategories.current.contains(prediction) ||
        confidence == null ||
        !confidence.isFinite ||
        confidence < 0 ||
        confidence > 1) {
      return null;
    }

    return context.bi(
      'نسبة الثقة: ${(confidence * 100).round()}%',
      'AI confidence: ${(confidence * 100).round()}%',
    );
  }

  Widget _buildCategoryRow({
    required BuildContext context,
    required String title,
    required String? value,
    required IconData icon,
    required Color color,
    String? detail,
  }) {
    final hasValue = value != null && value.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Icon(icon, color: color),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontSize: 13, color: Colors.grey),
                ),

                const SizedBox(height: 4),

                Text(
                  hasValue
                      ? context.categoryLabel(value)
                      : context.bi('غير متوفر', 'Not available'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: hasValue ? Colors.black87 : Colors.grey,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 4),
                  Tooltip(
                    message: context.bi(
                      'ثقة النموذج وليست الدقة المقاسة.',
                      'Model confidence, not measured accuracy.',
                    ),
                    child: Text(
                      detail,
                      style: TextStyle(fontSize: 13, color: color),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.bi('تصنيف البلاغ', 'Report Classification'),
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),

            const SizedBox(height: 12),
            if (legacyCategory != null &&
                legacyCategory!.trim().isNotEmpty &&
                (citizenSelection == null ||
                    citizenSelection!.trim().isEmpty)) ...[
              _buildCategoryRow(
                context: context,
                title: context.bi(
                  'التصنيف المسجل (مصدر غير مؤكد)',
                  'Stored category (unverified source)',
                ),
                value: legacyCategory,
                icon: Icons.info_outline,
                color: Colors.grey,
              ),
              const Divider(),
            ],

            _buildCategoryRow(
              context: context,
              title: context.bi('توقع الذكاء الاصطناعي', 'AI Prediction'),
              value: aiPrediction,
              detail: _confidenceLabel(context),
              icon: Icons.smart_toy_outlined,
              color: Colors.purple,
            ),

            const Divider(),

            _buildCategoryRow(
              context: context,
              title: context.bi('اختيار المواطن', 'Citizen Selection'),
              value: citizenSelection,
              icon: Icons.person_outline,
              color: Colors.blue,
            ),

            const Divider(),

            _buildCategoryRow(
              context: context,
              title: context.bi('التصنيف الرسمي', 'Official Category'),
              value: officialCategory,
              icon: Icons.verified_outlined,
              color: Colors.green,
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/l10n/ui_language.dart';

import '../../../core/theme/app_theme.dart';
import '../../../models/report_categories.dart';
import '../../../models/report_model.dart';
import '../../../shared/widgets/widgets.dart';

/// A bounded, scrollable dashboard, with one column on phones.
class HomeLayout extends StatelessWidget {
  const HomeLayout({super.key, required this.children, this.onRefresh});

  final List<Widget> children;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final list = LayoutBuilder(
      builder: (context, constraints) {
        final inset = constraints.maxWidth >= 700 ? 24.0 : 16.0;
        final extra = (constraints.maxWidth - 1120) / 2;
        final horizontal = extra > inset ? extra : inset;
        return ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(horizontal, 16, horizontal, 24),
          children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const SizedBox(height: 16),
              children[i],
            ],
          ],
        );
      },
    );
    return Directionality(
      textDirection: Directionality.of(context),
      child: onRefresh == null
          ? list
          : RefreshIndicator(onRefresh: onRefresh!, child: list),
    );
  }
}

class HomeColumns extends StatelessWidget {
  const HomeColumns({super.key, required this.first, required this.second});

  final Widget first, second;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (constraints.maxWidth < 760) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [first, const SizedBox(height: 16), second],
        );
      }
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: first),
          const SizedBox(width: 16),
          Expanded(child: second),
        ],
      );
    },
  );
}

class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onProfile,
    this.onRefresh,
    this.leading,
  });

  final String title, subtitle;
  final VoidCallback onProfile;
  final VoidCallback? onRefresh;
  final Widget? leading;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (leading != null) ...[leading!, const SizedBox(width: 10)],
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(subtitle, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
      ),
      if (onRefresh != null)
        IconButton(
          onPressed: onRefresh,
          icon: const Icon(Icons.refresh),
          tooltip: context.bi('تحديث البيانات', 'Refresh data'),
        ),
      IconButton(
        onPressed: onProfile,
        icon: const Icon(Icons.account_circle_outlined),
        tooltip: context.bi('الملف الشخصي', 'Profile'),
      ),
    ],
  );
}

class HomePanel extends StatelessWidget {
  const HomePanel({
    super.key,
    required this.title,
    required this.child,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final Widget child;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null)
              Flexible(
                child: TextButton(
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        child,
      ],
    ),
  );
}

class HomeStat extends StatelessWidget {
  const HomeStat({
    super.key,
    required this.value,
    required this.label,
    required this.icon,
    required this.color,
    required this.background,
    this.onTap,
  });

  final int value;
  final String label;
  final IconData icon;
  final Color color, background;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: background,
    borderRadius: BorderRadius.circular(12),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: color, size: 21),
            const SizedBox(height: 6),
            Text(
              '$value',
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    ),
  );
}

class HomeStatGrid extends StatelessWidget {
  const HomeStatGrid({super.key, required this.items});
  final List<HomeStat> items;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final minWidth = 112 * scale;
      final possible = ((constraints.maxWidth + 10) / (minWidth + 10)).floor();
      final columns = items.length >= 6 && constraints.maxWidth >= 850 * scale
          ? 6
          : items.length == 3 && constraints.maxWidth >= 250 * scale
          ? 3
          : possible.clamp(1, 3).toInt();
      final width = (constraints.maxWidth - (columns - 1) * 10) / columns;
      return Wrap(
        spacing: 10,
        runSpacing: 10,
        children: [
          for (final item in items) SizedBox(width: width, child: item),
        ],
      );
    },
  );
}

class HomeAction extends StatelessWidget {
  const HomeAction({
    super.key,
    required this.title,
    required this.icon,
    required this.onTap,
    this.subtitle,
  });

  final String title;
  final IconData icon;
  final VoidCallback onTap;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFF4F7FA),
    borderRadius: BorderRadius.circular(12),
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
      leading: Icon(icon, color: AppColors.primary),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: Icon(context.uiChevron, color: AppColors.primary),
      onTap: onTap,
    ),
  );
}

class HomeReportRow extends StatelessWidget {
  const HomeReportRow({
    super.key,
    required this.report,
    required this.onTap,
    this.status,
  });
  final ReportModel report;
  final String? status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, foreground, background) = switch (status ??
        report.effectiveDisplayStatus) {
      'awaiting_review' => (
        context.bi('بانتظار المراجعة', 'Awaiting review'),
        const Color(0xFF6D28D9),
        const Color(0xFFEDE9FE),
      ),
      'rejected' => (
        context.bi('مرفوض', 'Rejected'),
        AppColors.newFg,
        AppColors.newBg,
      ),
      'pending' => (
        context.bi('قيد الانتظار', 'Pending'),
        AppColors.newFg,
        AppColors.newBg,
      ),
      'in_progress' => (
        context.bi('قيد الإصلاح', 'In progress'),
        const Color(0xFF8A5800),
        AppColors.progressBg,
      ),
      'resolved' => (
        context.bi('تم الإنجاز', 'Resolved'),
        const Color(0xFF166534),
        AppColors.doneBg,
      ),
      _ => (
        context.bi('حالة غير معروفة', 'Unknown status'),
        AppColors.muted,
        const Color(0xFFF0F2F3),
      ),
    };
    return Material(
      color: const Color(0xFFF7F9FA),
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: AppColors.primarySoft,
                child: Icon(
                  ReportCategories.icon(report.displayCategory),
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.categoryLabel(report.displayCategory),
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '#${report.reportId}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                    if (report.description.isNotEmpty)
                      Text(
                        report.description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: background,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            label,
                            style: TextStyle(color: foreground, fontSize: 12),
                          ),
                        ),
                        Text(
                          fmtDate(report.createdAt),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Icon(context.uiChevron, color: AppColors.muted),
            ],
          ),
        ),
      ),
    );
  }
}

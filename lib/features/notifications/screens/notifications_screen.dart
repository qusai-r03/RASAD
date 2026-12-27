import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

enum RasdNotificationType { nearbyReport, reportStatus }

class RasdNotificationViewData {
  final String id;
  final String reportId;
  final String title;
  final String message;
  final DateTime? createdAt;
  final bool isRead;
  final RasdNotificationType type;

  const RasdNotificationViewData({
    required this.id,
    required this.reportId,
    required this.title,
    required this.message,
    required this.createdAt,
    required this.isRead,
    required this.type,
  });
}

class NotificationsScreen extends StatefulWidget {
  final List<RasdNotificationViewData> notifications;

  final ValueChanged<RasdNotificationViewData> onOpen;
  final Future<void> Function()? onRefresh;

  final bool isArabic;
  final bool isLoading;
  final bool hasError;
  final bool isBusy;

  const NotificationsScreen({
    super.key,
    required this.notifications,
    required this.onOpen,
    this.onRefresh,
    this.isArabic = true,
    this.isLoading = false,
    this.hasError = false,
    this.isBusy = false,
  });

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _unreadOnly = false;

  String label(String ar, String en) {
    return widget.isArabic ? ar : en;
  }

  int get unreadCount =>
      widget.notifications.where((notification) => !notification.isRead).length;

  @override
  Widget build(BuildContext context) {
    final notifications = widget.notifications.where((notification) {
      return !_unreadOnly || !notification.isRead;
    }).toList();

    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          centerTitle: true,
          title: Text(label('الإشعارات', 'Notifications')),
          actions: [
            if (widget.onRefresh != null)
              IconButton(
                tooltip: label('تحديث', 'Refresh'),
                onPressed: widget.isLoading || widget.isBusy
                    ? null
                    : widget.onRefresh,
                icon: const Icon(Icons.refresh),
              ),
          ],
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 650),
              child: buildBody(notifications),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildBody(List<RasdNotificationViewData> notifications) {
    if (widget.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (widget.hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 16),
              Text(
                label('تعذر تحميل الإشعارات', 'Unable to load notifications'),
              ),
              if (widget.onRefresh != null)
                TextButton(
                  onPressed: widget.onRefresh,
                  child: Text(label('إعادة المحاولة', 'Retry')),
                ),
            ],
          ),
        ),
      );
    }

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: AppDecor.card(color: AppColors.primarySoft),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 26,
                backgroundColor: Colors.white,
                child: Icon(
                  Icons.notifications_none,
                  color: AppColors.primary,
                  size: 30,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label('الإشعارات غير المقروءة', 'Unread notifications'),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              Text(
                '$unreadCount',
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 18),

        Wrap(
          spacing: 8,
          children: [
            ChoiceChip(
              label: Text(label('الكل', 'All')),
              selected: !_unreadOnly,
              onSelected: (_) {
                setState(() {
                  _unreadOnly = false;
                });
              },
            ),
            ChoiceChip(
              label: Text(label('غير مقروءة', 'Unread')),
              selected: _unreadOnly,
              onSelected: (_) {
                setState(() {
                  _unreadOnly = true;
                });
              },
            ),
          ],
        ),

        const SizedBox(height: 16),

        if (notifications.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 45),
            child: Column(
              children: [
                const Icon(
                  Icons.notifications_off_outlined,
                  size: 60,
                  color: AppColors.muted,
                ),
                const SizedBox(height: 16),
                Text(
                  _unreadOnly
                      ? label(
                          'لا توجد إشعارات غير مقروءة',
                          'No unread notifications',
                        )
                      : label('لا توجد إشعارات حالياً', 'No notifications yet'),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),

        for (final notification in notifications)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: buildNotificationCard(notification),
          ),
      ],
    );
  }

  Widget buildNotificationCard(RasdNotificationViewData notification) {
    final isNearby = notification.type == RasdNotificationType.nearbyReport;

    final color = notification.isRead ? Colors.white : AppColors.primarySoft;

    final createdAt = notification.createdAt?.toLocal();

    return Material(
      color: color,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        key: ValueKey('notification-${notification.id}'),
        borderRadius: BorderRadius.circular(18),
        onTap: widget.isBusy ? null : () => widget.onOpen(notification),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                backgroundColor: Colors.white,
                child: Icon(
                  isNearby
                      ? Icons.location_on_outlined
                      : Icons.assignment_outlined,
                  color: AppColors.primary,
                ),
              ),

              const SizedBox(width: 12),

              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isNearby
                          ? label('بلاغ قريب', 'Nearby report')
                          : label('تحديث البلاغ', 'Report update'),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.primary,
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      notification.title,
                      style: TextStyle(
                        fontWeight: notification.isRead
                            ? FontWeight.w500
                            : FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),

                    const SizedBox(height: 6),

                    Text(
                      notification.message,
                      style: const TextStyle(color: AppColors.muted),
                    ),

                    if (createdAt != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        MaterialLocalizations.of(context)
                            .formatCompactDate(createdAt),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],

                    if (notification.reportId.trim().isNotEmpty) ...[
                      const SizedBox(height: 10),
                      Text(
                        isNearby
                            ? label(
                                'عرض الموقع على الخريطة',
                                'View location on map',
                              )
                            : label('عرض تفاصيل البلاغ', 'View report details'),
                        style: const TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              if (!notification.isRead)
                const Icon(Icons.circle, size: 10, color: AppColors.primary),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../notifications/screens/notifications_screen.dart';
import 'home_layout.dart';

class NearbyAlertsPanel extends StatelessWidget {
  final int? savedPlacesCount;
  final int? unreadCount;

  final RasdNotificationViewData? latestNearbyAlert;

  final VoidCallback onOpenSavedPlaces;
  final VoidCallback onOpenNotifications;
  final ValueChanged<RasdNotificationViewData> onOpenAlert;

  final bool isArabic;
  final bool isLoading;
  final bool hasError;

  const NearbyAlertsPanel({
    super.key,
    required this.savedPlacesCount,
    required this.unreadCount,
    required this.onOpenSavedPlaces,
    required this.onOpenNotifications,
    required this.onOpenAlert,
    this.latestNearbyAlert,
    this.isArabic = true,
    this.isLoading = false,
    this.hasError = false,
  });

  String label(String ar, String en) {
    return isArabic ? ar : en;
  }

  @override
  Widget build(BuildContext context) {
    final alert = latestNearbyAlert;

    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,

      child: HomePanel(
        title: label('الأماكن والتنبيهات', 'Places and alerts'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            buildShortcut(
              icon: Icons.bookmark_outline,
              title: label('الأماكن المحفوظة', 'Saved places'),
              subtitle: savedPlacesCount == null
                  ? null
                  : label(
                      '$savedPlacesCount من 3 أماكن',
                      '$savedPlacesCount of 3 places',
                    ),
              onTap: onOpenSavedPlaces,
            ),

            const SizedBox(height: 8),

            buildShortcut(
              icon: Icons.notifications_none,
              title: label('الإشعارات', 'Notifications'),
              subtitle: unreadCount == null
                  ? null
                  : label(
                      '$unreadCount إشعارات غير مقروءة',
                      '$unreadCount unread notifications',
                    ),
              onTap: onOpenNotifications,
            ),

            const SizedBox(height: 12),

            if (isLoading)
              const LinearProgressIndicator()
            else if (hasError)
              Text(
                label(
                  'تعذر تحميل التنبيهات القريبة',
                  'Unable to load nearby alerts',
                ),
                style: const TextStyle(color: AppColors.muted),
              )
            else if (alert != null &&
                alert.type == RasdNotificationType.nearbyReport)
              Material(
                color: AppColors.progressBg,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onOpenAlert(alert),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.location_on_outlined,
                          color: AppColors.progressFg,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                alert.title,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 5),
                              Text(alert.message),
                              const SizedBox(height: 8),
                              Text(
                                label('عرض على الخريطة', 'View on map'),
                                style: const TextStyle(
                                  color: AppColors.primary,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Text(
                label(
                  'لا توجد تنبيهات قريبة حالياً',
                  'No nearby alerts at the moment',
                ),
                style: const TextStyle(color: AppColors.muted),
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
  }

  Widget buildShortcut({
    required IconData icon,
    required String title,
    String? subtitle,
    required VoidCallback onTap,
  }) {
    return Material(
      color: AppColors.bg,
      borderRadius: BorderRadius.circular(12),
      child: ListTile(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        leading: Icon(icon, color: AppColors.primary),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: Icon(
          isArabic ? Icons.chevron_left : Icons.chevron_right,
          color: AppColors.primary,
        ),
        onTap: onTap,
      ),
    );
  }
}

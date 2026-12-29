import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../saved_places/saved_places_preview.dart';
import '../../saved_places/screens/saved_places_page.dart';
import '../../../app/router.dart';
import '../../alerts/citizen_alerts.dart';
import '../../notifications/screens/notifications_page.dart';

const _previewEnabled =
    kDebugMode && bool.fromEnvironment('ENABLE_WEEK78_PREVIEW');

class Week78SavedPlacesPage extends StatefulWidget {
  final bool isArabic;

  const Week78SavedPlacesPage({super.key, required this.isArabic});

  @override
  State<Week78SavedPlacesPage> createState() => _Week78SavedPlacesPageState();
}

class _Week78SavedPlacesPageState extends State<Week78SavedPlacesPage> {
  late final SavedPlacesRepository _repository = _previewEnabled
      ? PreviewSavedPlacesRepository()
      : ApiSavedPlaces(
          CitizenAlerts.forUser(
            roleService,
            roleService.getCurrentUser()?.id ?? '',
          ),
        );

  @override
  Widget build(BuildContext context) {
    final page = SavedPlacesPage(
      repository: _repository,
      isArabic: widget.isArabic,
    );

    if (!_previewEnabled) return page;

    return Banner(
      message: 'PREVIEW',
      location: BannerLocation.topEnd,
      child: page,
    );
  }
}

class Week78NotificationsPage extends StatelessWidget {
  final String citizenId;
  final bool isArabic;

  const Week78NotificationsPage({
    super.key,
    required this.citizenId,
    required this.isArabic,
  });

  @override
  Widget build(BuildContext context) {
    return NotificationsPage(
      key: ValueKey((citizenId, isArabic)),
      repository: ApiNotifications(
        CitizenAlerts.forUser(roleService, citizenId),
        arabic: isArabic,
      ),
      citizenId: citizenId,
      isArabic: isArabic,
    );
  }
}

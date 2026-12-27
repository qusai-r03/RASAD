import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../saved_places/saved_places_preview.dart';
import '../../saved_places/screens/saved_places_page.dart';
import '../../saved_places/screens/saved_place_editor_screen.dart';
import '../../notifications/screens/notifications_page.dart';
import '../../notifications/screens/notifications_screen.dart';

const _previewEnabled =
    kDebugMode && bool.fromEnvironment('ENABLE_WEEK78_PREVIEW');

class PendingSavedPlacesRepository implements SavedPlacesRepository {
  const PendingSavedPlacesRepository();

  @override
  Future<List<SavedPlaceRecord>> load() async {
    throw StateError('Saved places backend is not connected');
  }

  @override
  Future<void> add(SavedPlaceDraft draft) async {
    throw StateError('Saved places backend is not connected');
  }

  @override
  Future<void> update(String id, SavedPlaceDraft draft) async {
    throw StateError('Saved places backend is not connected');
  }

  @override
  Future<void> delete(String id) async {
    throw StateError('Saved places backend is not connected');
  }
}

class PendingNotificationsRepository implements NotificationsRepository {
  const PendingNotificationsRepository();

  @override
  Future<List<RasdNotificationViewData>> load() async {
    throw StateError('Notifications backend is not connected');
  }

  @override
  Future<void> markAsRead(String notificationId) async {
    throw StateError('Notifications backend is not connected');
  }
}

class Week78SavedPlacesPage extends StatefulWidget {
  final bool isArabic;

  const Week78SavedPlacesPage({super.key, required this.isArabic});

  @override
  State<Week78SavedPlacesPage> createState() => _Week78SavedPlacesPageState();
}

class _Week78SavedPlacesPageState extends State<Week78SavedPlacesPage> {
  late final SavedPlacesRepository _repository = _previewEnabled
      ? PreviewSavedPlacesRepository()
      : const PendingSavedPlacesRepository();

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
      repository: const PendingNotificationsRepository(),
      citizenId: citizenId,
      isArabic: isArabic,
    );
  }
}

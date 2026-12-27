import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../models/user_role.dart';
import '../../map/shared_map.dart';
import 'notifications_screen.dart';

abstract class NotificationsRepository {
  Future<List<RasdNotificationViewData>> load();

  Future<void> markAsRead(String notificationId);
}

class NotificationsPage extends StatefulWidget {
  final NotificationsRepository repository;
  final String citizenId;
  final bool isArabic;

  const NotificationsPage({
    super.key,
    required this.repository,
    required this.citizenId,
    this.isArabic = true,
  });

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  List<RasdNotificationViewData> _notifications = [];

  bool _isLoading = true;
  bool _hasError = false;
  bool _isBusy = false;

  bool get _hasValidSession =>
      !roleService.isRestoringSession &&
      roleService.getCurrentUser()?.id == widget.citizenId &&
      roleService.getCurrentUserRole() == UserRole.citizen;

  String label(String ar, String en) {
    return widget.isArabic ? ar : en;
  }

  @override
  void initState() {
    super.initState();
    roleService.addListener(_sessionChanged);
    _loadNotifications();
  }

  @override
  void dispose() {
    roleService.removeListener(_sessionChanged);
    super.dispose();
  }

  void _sessionChanged() {
    if (!mounted) return;

    if (!_hasValidSession) {
      setState(() {
        _notifications = [];
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  Future<void> _loadNotifications() async {
    if (!mounted) return;

    if (!_hasValidSession) {
      setState(() {
        _notifications = [];
        _isLoading = false;
        _hasError = true;
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final notifications = await widget.repository.load();

      if (!mounted || !_hasValidSession) return;

      setState(() {
        _notifications = notifications;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted || !_hasValidSession) return;

      setState(() {
        _hasError = true;
        _isLoading = false;
      });
    }
  }

  Future<void> _openNotification(RasdNotificationViewData notification) async {
    if (_isBusy || !_hasValidSession) return;

    setState(() => _isBusy = true);

    try {
      String? destination;

      if (notification.reportId.trim().isNotEmpty) {
        final mapLocation = reportMapLocation(notification.reportId);

        if (notification.type == RasdNotificationType.nearbyReport) {
          destination = mapLocation;
        } else {
          final id = Uri.encodeComponent(notification.reportId);

          destination = '/reports/$id';
        }
      }

      if (!notification.isRead) {
        await widget.repository.markAsRead(notification.id);
      }

      if (!mounted || !_hasValidSession) return;

      if (destination != null) {
        context.go(destination);
      } else {
        await _loadNotifications();
      }
    } catch (_) {
      if (!mounted || !_hasValidSession) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            label('تعذر فتح الإشعار', 'Unable to open notification'),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return NotificationsScreen(
      notifications: _hasValidSession ? _notifications : const [],
      isArabic: widget.isArabic,
      isLoading: _isLoading,
      hasError: _hasError || !_hasValidSession,
      isBusy: _isBusy,
      onRefresh: _loadNotifications,
      onOpen: _openNotification,
    );
  }
}

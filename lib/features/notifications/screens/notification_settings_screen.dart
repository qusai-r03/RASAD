import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/l10n/ui_language.dart';
import '../../../core/theme/app_theme.dart';

import '../../alerts/citizen_alerts.dart';

class NotificationSettingsScreen extends StatefulWidget {
  final String citizenId;

  final CitizenAlerts? api;

  const NotificationSettingsScreen({
    super.key,
    required this.citizenId,
    this.api,
  });

  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool _reportUpdates = true;
  bool _nearbyAlerts = true;
  bool _loading = true;
  bool _saving = false;
  bool _hasError = false;

  String _key(String name) =>
      'notifications.${Uri.encodeComponent(widget.citizenId)}.$name';

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    setState(() {
      _loading = true;
      _hasError = false;
    });

    try {
      final api = widget.api;
      if (api != null) {
        final settings = await api.settings();
        if (!mounted) return;
        setState(() {
          _reportUpdates = settings.reportUpdates;
          _nearbyAlerts = settings.nearbyAlerts;
        });
        return;
      }
      final prefs = await SharedPreferences.getInstance();

      if (!mounted) return;

      setState(() {
        _reportUpdates = prefs.getBool(_key('report_updates')) ?? true;

        _nearbyAlerts = prefs.getBool(_key('nearby_alerts')) ?? true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _hasError = true);
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _saveSetting(String name, bool value) async {
    if (_saving) return;

    setState(() => _saving = true);

    try {
      final api = widget.api;
      if (api != null) {
        final settings = await api.settings((
          reportUpdates: name == 'report_updates' ? value : _reportUpdates,
          nearbyAlerts: name == 'nearby_alerts' ? value : _nearbyAlerts,
        ));
        if (!mounted) return;
        setState(() {
          _reportUpdates = settings.reportUpdates;
          _nearbyAlerts = settings.nearbyAlerts;
        });
        return;
      }
      final prefs = await SharedPreferences.getInstance();
      final saved = await prefs.setBool(_key(name), value);

      if (!saved) {
        throw StateError('Unable to save setting');
      }

      if (!mounted) return;

      setState(() {
        if (name == 'report_updates') {
          _reportUpdates = value;
        } else {
          _nearbyAlerts = value;
        }
      });
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.bi('تعذر حفظ الإعدادات.', 'Unable to save settings.'),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: true,
        title: Text(context.bi('إعدادات الإشعارات', 'Notification settings')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _hasError
          ? Center(
              child: TextButton(
                onPressed: _loadSettings,
                child: Text(
                  context.bi(
                    'تعذر التحميل. إعادة المحاولة',
                    'Unable to load. Retry',
                  ),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Material(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      SwitchListTile(
                        key: const Key('report-update-setting'),
                        secondary: const Icon(
                          Icons.assignment_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          context.bi('تحديثات بلاغاتي', 'My report updates'),
                        ),
                        subtitle: Text(
                          context.bi(
                            'إشعارات عند تغير حالة بلاغاتي',
                            'Notifications when my report status changes',
                          ),
                        ),
                        value: _reportUpdates,
                        onChanged: _saving
                            ? null
                            : (value) => _saveSetting('report_updates', value),
                      ),
                      const Divider(height: 1),
                      SwitchListTile(
                        key: const Key('nearby-alert-setting'),
                        secondary: const Icon(
                          Icons.location_on_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text(
                          context.bi(
                            'تنبيهات الأماكن المحفوظة',
                            'Saved place alerts',
                          ),
                        ),
                        subtitle: Text(
                          context.bi(
                            'تنبيهات عن البلاغات القريبة من أماكني',
                            'Alerts about reports near my saved places',
                          ),
                        ),
                        value: _nearbyAlerts,
                        onChanged: _saving
                            ? null
                            : (value) => _saveSetting('nearby_alerts', value),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  widget.api != null
                      ? context.bi(
                          'تُحفظ التفضيلات في حسابك وتتحكم بإشعارات التطبيق.',
                          'These preferences control your in-app inbox across devices.',
                        )
                      : context.bi(
                          'تُحفظ التفضيلات على هذا الجهاز. لم يتم ربط خدمة إرسال الإشعارات بعد.',
                          'Preferences are saved on this device. Notification delivery is not connected yet.',
                        ),
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
    );
  }
}

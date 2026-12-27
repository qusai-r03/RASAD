import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../core/l10n/app_language.dart';
import '../../core/l10n/app_strings.dart';
import '../../core/services/auth_service.dart';
import '../../core/theme/app_theme.dart';
import '../../models/user_role.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  bool _changingLanguage = false;

  Future<DocumentSnapshot<Map<String, dynamic>>>? _profileFuture;

  String? _profileKey;

  String label(String ar, String en) {
    return Localizations.localeOf(context).languageCode == 'ar' ? ar : en;
  }

  void _comingSoon() {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.tr('soon'))));
  }

  Future<void> _logout() async {
    try {
      await AuthService().signOut();
      roleService.completeSessionRestore(null);
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            label(
              'تعذر تسجيل الخروج. حاول مجدداً.',
              'Unable to sign out. Please try again.',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _selectLanguage() async {
    if (_changingLanguage) return;

    setState(() => _changingLanguage = true);

    try {
      final currentLanguage = AppLanguage.locale.value.languageCode;

      final selectedLanguage = await showModalBottomSheet<String>(
        context: context,
        builder: (sheetContext) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    context.tr('selectLanguage'),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),

                  const SizedBox(height: 16),

                  ListTile(
                    leading: const Icon(Icons.language),
                    title: const Text('العربية'),
                    trailing: currentLanguage == 'ar'
                        ? const Icon(
                            Icons.check_circle,
                            color: AppColors.primary,
                          )
                        : null,
                    onTap: () {
                      Navigator.pop(sheetContext, 'ar');
                    },
                  ),

                  const Divider(),

                  ListTile(
                    leading: const Icon(Icons.language),
                    title: const Text('English'),
                    trailing: currentLanguage == 'en'
                        ? const Icon(
                            Icons.check_circle,
                            color: AppColors.primary,
                          )
                        : null,
                    onTap: () {
                      Navigator.pop(sheetContext, 'en');
                    },
                  ),
                ],
              ),
            ),
          );
        },
      );

      if (!mounted ||
          selectedLanguage == null ||
          selectedLanguage == currentLanguage) {
        return;
      }

      await AppLanguage.setLanguage(selectedLanguage);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            selectedLanguage == 'ar'
                ? 'تم تغيير اللغة بنجاح'
                : 'Language changed successfully',
          ),
        ),
      );
    } catch (_) {
      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            label('تعذر تغيير اللغة.', 'Unable to change language.'),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _changingLanguage = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = roleService.getCurrentUser();
    final authUser = FirebaseAuth.instance.currentUser;

    final role = currentUser?.role;
    final uid = authUser?.uid;

    if (uid == null || currentUser == null || currentUser.id != uid) {
      return Scaffold(
        body: Center(child: Text(label('يرجى تسجيل الدخول', 'Please sign in'))),
      );
    }

    final collection = role == UserRole.employee ? 'employees' : 'citizens';

    final profileKey = '$collection/$uid';

    if (_profileKey != profileKey) {
      _profileKey = profileKey;

      _profileFuture = FirebaseFirestore.instance
          .collection(collection)
          .doc(uid)
          .get();
    }

    return Scaffold(
      appBar: AppBar(centerTitle: true, title: Text(context.tr('profile'))),

      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          FutureBuilder<DocumentSnapshot<Map<String, dynamic>>>(
            future: _profileFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                );
              }

              if (snapshot.hasError) {
                return Text(
                  label(
                    'تعذر تحميل بيانات الملف الشخصي',
                    'Unable to load profile information',
                  ),
                );
              }

              if (!snapshot.hasData || !snapshot.data!.exists) {
                return Text(
                  label(
                    'لم يتم العثور على بيانات الحساب',
                    'Account information not found',
                  ),
                );
              }

              final data = snapshot.data!.data() ?? {};

              final firstName = data['firstName'] as String? ?? '';

              final lastName = data['lastName'] as String? ?? '';

              final name = '$firstName $lastName'.trim();

              final nationalId =
                  data['nationalId'] as String? ??
                  label('غير متوفر', 'Unavailable');

              final municipalityId = data['municipalityId'] as String?;

              return Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 22,
                  horizontal: 20,
                ),
                decoration: BoxDecoration(
                  color: AppColors.primarySoft,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    const CircleAvatar(
                      radius: 38,
                      backgroundColor: Color(0xFFBFDCE8),
                      child: Icon(
                        Icons.person,
                        size: 46,
                        color: Color(0xFF1E4D5C),
                      ),
                    ),

                    const SizedBox(height: 10),

                    Text(
                      name.isEmpty ? label('مستخدم رصد', 'RASD user') : name,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                      ),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      role == UserRole.employee
                          ? context.tr('employee')
                          : context.tr('citizen'),
                      style: const TextStyle(color: AppColors.muted),
                    ),

                    const SizedBox(height: 5),

                    Text(
                      '${context.tr('nationalId')}: $nationalId',
                      style: const TextStyle(color: AppColors.muted),
                    ),

                    if (role == UserRole.employee && municipalityId != null)
                      Text(
                        '${label('البلدية', 'Municipality')}: $municipalityId',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                  ],
                ),
              );
            },
          ),

          const SizedBox(height: 16),

          Text(
            context.tr('settings'),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),

          const SizedBox(height: 12),

          Container(
            decoration: AppDecor.card(radius: 16),
            child: Column(
              children: [
                _profileItem(Icons.person_outline, context.tr('editData')),

                const Divider(height: 1),

                _profileItem(Icons.lock_outline, context.tr('changePass')),

                const Divider(height: 1),

                if (role == UserRole.citizen)
                  _profileItem(
                    Icons.notifications_none,
                    label('إعدادات الإشعارات', 'Notification settings'),
                    onTap: () => context.push('/notification-settings'),
                  )
                else
                  _profileItem(
                    Icons.notifications_none,
                    context.tr('notifications'),
                  ),

                const Divider(height: 1),

                ListTile(
                  key: const Key('language-settings'),
                  leading: const Icon(Icons.language, color: AppColors.primary),
                  title: Text(context.tr('language')),
                  subtitle: Text(
                    AppLanguage.locale.value.languageCode == 'ar'
                        ? 'العربية'
                        : 'English',
                  ),
                  trailing: Icon(
                    Directionality.of(context) == TextDirection.rtl
                        ? Icons.chevron_left
                        : Icons.chevron_right,
                    color: AppColors.muted,
                  ),
                  onTap: _changingLanguage ? null : _selectLanguage,
                ),

                const Divider(height: 1),

                _profileItem(Icons.help_outline, context.tr('help')),
              ],
            ),
          ),

          const SizedBox(height: 18),

          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.newFg,
              backgroundColor: AppColors.newBg.withValues(alpha: 0.4),
              side: const BorderSide(color: AppColors.newFg),
            ),
            onPressed: _logout,
            icon: const Icon(Icons.logout),
            label: Text(context.tr('logout')),
          ),
        ],
      ),
    );
  }

  Widget _profileItem(IconData icon, String title, {VoidCallback? onTap}) {
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(icon, color: AppColors.muted),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        trailing: Icon(
          Directionality.of(context) == TextDirection.rtl
              ? Icons.chevron_left
              : Icons.chevron_right,
          color: AppColors.muted,
        ),
        onTap: onTap ?? _comingSoon,
      ),
    );
  }
}

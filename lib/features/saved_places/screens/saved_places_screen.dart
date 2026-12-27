import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';

class SavedPlaceViewData {
  final String id;
  final String name;
  final String address;
  final bool alertsEnabled;

  const SavedPlaceViewData({
    required this.id,
    required this.name,
    required this.address,
    required this.alertsEnabled,
  });
}

class SavedPlacesScreen extends StatelessWidget {
  static const int maxPlaces = 3;

  final List<SavedPlaceViewData> places;
  final VoidCallback onAdd;
  final ValueChanged<SavedPlaceViewData> onEdit;
  final ValueChanged<SavedPlaceViewData> onDelete;
  final VoidCallback? onRetry;

  final bool isArabic;
  final bool isLoading;
  final bool isBusy;
  final bool hasError;

  const SavedPlacesScreen({
    super.key,
    required this.places,
    required this.onAdd,
    required this.onEdit,
    required this.onDelete,
    this.onRetry,
    this.isArabic = true,
    this.isLoading = false,
    this.isBusy = false,
    this.hasError = false,
  });

  String label(String ar, String en) {
    return isArabic ? ar : en;
  }

  bool get canAdd =>
      !isLoading && !isBusy && !hasError && places.length < maxPlaces;

  Future<void> confirmDelete(
    BuildContext context,
    SavedPlaceViewData place,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        return Directionality(
          textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
          child: AlertDialog(
            title: Text(label('حذف المكان', 'Delete place')),
            content: Text(
              label(
                'هل تريد حذف ${place.name}؟',
                'Do you want to delete ${place.name}?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.pop(dialogContext, false);
                },
                child: Text(label('إلغاء', 'Cancel')),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.red.shade700,
                  foregroundColor: Colors.white,
                ),
                onPressed: () {
                  Navigator.pop(dialogContext, true);
                },
                child: Text(label('حذف', 'Delete')),
              ),
            ],
          ),
        );
      },
    );

    if (!context.mounted) return;

    if (confirmed == true && !isBusy) {
      onDelete(place);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          title: Text(label('الأماكن المحفوظة', 'Saved places')),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: buildBody(context),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildBody(BuildContext context) {
    if (isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    if (hasError) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48),
              const SizedBox(height: 16),
              Text(
                label(
                  'تعذر تحميل الأماكن المحفوظة',
                  'Unable to load saved places',
                ),
                textAlign: TextAlign.center,
              ),
              if (onRetry != null)
                TextButton(
                  onPressed: onRetry,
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
          padding: const EdgeInsets.all(20),
          decoration: AppDecor.card(color: AppColors.primarySoft),
          child: Column(
            children: [
              const Icon(
                Icons.location_on_outlined,
                size: 46,
                color: AppColors.primary,
              ),
              const SizedBox(height: 10),
              Text(
                label('أماكنك المهمة', 'Your important places'),
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                label(
                  'احفظ الأماكن التي تهمك لتلقي التنبيهات عن البلاغات القريبة منها.',
                  'Save important places to receive alerts about nearby reports.',
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Text(
                '${places.length} / $maxPlaces',
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: (places.length / maxPlaces).clamp(0.0, 1.0).toDouble(),
                color: AppColors.primary,
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        if (places.isEmpty)
          Container(
            padding: const EdgeInsets.all(28),
            decoration: AppDecor.card(),
            child: Column(
              children: [
                const Icon(
                  Icons.bookmark_border,
                  size: 52,
                  color: AppColors.muted,
                ),
                const SizedBox(height: 12),
                Text(
                  label('لا توجد أماكن محفوظة حالياً', 'No saved places yet'),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),

        for (final place in places)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: buildPlaceCard(context, place),
          ),

        const SizedBox(height: 16),

        FilledButton.icon(
          key: const Key('add-saved-place'),
          onPressed: canAdd ? onAdd : null,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size(0, 52),
          ),
          icon: const Icon(Icons.add_location_alt_outlined),
          label: Text(label('إضافة مكان جديد', 'Add new place')),
        ),

        if (places.length >= maxPlaces)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              label(
                'وصلت إلى الحد الأقصى للأماكن المحفوظة.',
                'You have reached the saved places limit.',
              ),
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
      ],
    );
  }

  Widget buildPlaceCard(BuildContext context, SavedPlaceViewData place) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: AppDecor.card(),
      child: Row(
        children: [
          const CircleAvatar(
            backgroundColor: AppColors.primarySoft,
            child: Icon(Icons.place_outlined, color: AppColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (place.address.isNotEmpty)
                  Text(
                    place.address,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                const SizedBox(height: 6),
                Text(
                  place.alertsEnabled
                      ? label('التنبيهات مفعلة', 'Alerts enabled')
                      : label('التنبيهات متوقفة', 'Alerts disabled'),
                  style: TextStyle(
                    color: place.alertsEnabled
                        ? AppColors.doneFg
                        : AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('edit-${place.id}'),
            tooltip: label('تعديل', 'Edit'),
            onPressed: isBusy ? null : () => onEdit(place),
            icon: const Icon(Icons.edit_outlined, color: AppColors.primary),
          ),
          IconButton(
            key: ValueKey('delete-${place.id}'),
            tooltip: label('حذف', 'Delete'),
            onPressed: isBusy ? null : () => confirmDelete(context, place),
            icon: const Icon(Icons.delete_outline, color: Colors.red),
          ),
        ],
      ),
    );
  }
}

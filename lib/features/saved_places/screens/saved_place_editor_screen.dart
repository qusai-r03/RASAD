import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/theme/app_theme.dart';

class SavedPlaceDraft {
  final String name;
  final String address;
  final double latitude;
  final double longitude;
  final bool alertsEnabled;

  const SavedPlaceDraft({
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    required this.alertsEnabled,
  });
}

class SavedPlaceEditorScreen extends StatefulWidget {
  final SavedPlaceDraft? initialPlace;
  final bool isArabic;
  final bool showTiles;

  const SavedPlaceEditorScreen({
    super.key,
    this.initialPlace,
    this.isArabic = true,
    this.showTiles = true,
  });

  @override
  State<SavedPlaceEditorScreen> createState() => _SavedPlaceEditorScreenState();
}

class _SavedPlaceEditorScreenState extends State<SavedPlaceEditorScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nameController;
  late final TextEditingController _addressController;
  late bool _alertsEnabled;

  LatLng? _selectedLocation;

  bool get isEditing => widget.initialPlace != null;

  String label(String ar, String en) {
    return widget.isArabic ? ar : en;
  }

  @override
  void initState() {
    super.initState();

    final place = widget.initialPlace;

    _nameController = TextEditingController(text: place?.name ?? '');

    _addressController = TextEditingController(text: place?.address ?? '');

    _alertsEnabled = place?.alertsEnabled ?? true;

    if (place != null) {
      _selectedLocation = LatLng(place.latitude, place.longitude);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final location = _selectedLocation;

    if (location == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            label(
              'يرجى تحديد الموقع على الخريطة',
              'Please select a location on the map',
            ),
          ),
        ),
      );
      return;
    }

    final draft = SavedPlaceDraft(
      name: _nameController.text.trim(),
      address: _addressController.text.trim(),
      latitude: location.latitude,
      longitude: location.longitude,
      alertsEnabled: _alertsEnabled,
    );

    Navigator.pop(context, draft);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: widget.isArabic ? TextDirection.rtl : TextDirection.ltr,
      child: Scaffold(
        backgroundColor: AppColors.bg,
        appBar: AppBar(
          backgroundColor: AppColors.primary,
          foregroundColor: Colors.white,
          centerTitle: true,
          title: Text(
            isEditing
                ? label('تعديل المكان', 'Edit place')
                : label('إضافة مكان', 'Add place'),
          ),
        ),
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: Form(
                key: _formKey,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      label('اسم المكان', 'Place name'),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 17,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextFormField(
                      controller: _nameController,
                      maxLength: 60,
                      decoration: AppDecor.input(
                        hint: label(
                          'مثال: المنزل أو الجامعة',
                          'Example: Home or University',
                        ),
                        icon: Icons.bookmark_outline,
                      ),
                      validator: (value) {
                        if (value == null || value.trim().isEmpty) {
                          return label(
                            'يرجى إدخال اسم المكان',
                            'Enter a place name',
                          );
                        }

                        return null;
                      },
                    ),
                    const SizedBox(height: 12),

                    Text(
                      label('اسم المنطقة (اختياري)', 'Area name (optional)'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),

                    TextFormField(
                      controller: _addressController,
                      maxLength: 120,
                      decoration: AppDecor.input(
                        hint: label('اسم المنطقة', 'Area name'),
                        icon: Icons.location_city,
                      ),
                    ),

                    const SizedBox(height: 16),

                    Text(
                      label('تحديد الموقع', 'Select location'),
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),

                    Text(
                      label(
                        'اضغط على الخريطة لتحديد المكان الذي تريد حفظه.',
                        'Tap the map to select the place you want to save.',
                      ),
                      style: const TextStyle(color: AppColors.muted),
                    ),

                    const SizedBox(height: 12),

                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: SizedBox(
                        height: 280,
                        child: Stack(
                          children: [
                            FlutterMap(
                              options: MapOptions(
                                initialCenter:
                                    _selectedLocation ??
                                    const LatLng(32.5525, 35.8493),
                                initialZoom: 13,
                                minZoom: 3,
                                maxZoom: 19,
                                onTap: (_, point) {
                                  setState(() {
                                    _selectedLocation = point;
                                  });
                                },
                              ),
                              children: [
                                if (widget.showTiles)
                                  TileLayer(
                                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                                    userAgentPackageName: 'com.example.rasd',
                                    maxNativeZoom: 19,
                                  ),

                                if (_selectedLocation != null)
                                  MarkerLayer(
                                    markers: [
                                      Marker(
                                        point: _selectedLocation!,
                                        width: 48,
                                        height: 48,
                                        child: const Icon(
                                          Icons.location_on,
                                          size: 44,
                                          color: AppColors.primary,
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                            const Positioned(
                              bottom: 0,
                              left: 0,
                              child: ColoredBox(
                                color: Colors.white,
                                child: Text(
                                  '© OpenStreetMap contributors',
                                  style: TextStyle(fontSize: 10),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: AppDecor.card(),
                      child: Row(
                        children: [
                          Icon(
                            _selectedLocation != null
                                ? Icons.check_circle
                                : Icons.info_outline,
                            color: _selectedLocation != null
                                ? AppColors.doneFg
                                : AppColors.muted,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _selectedLocation != null
                                  ? label(
                                      'تم تحديد الموقع بنجاح',
                                      'Location selected',
                                    )
                                  : label(
                                      'لم يتم تحديد الموقع بعد',
                                      'No location selected yet',
                                    ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 16),

                    Container(
                      decoration: AppDecor.card(),
                      child: Material(
                        type: MaterialType.transparency,
                        child: SwitchListTile(
                          value: _alertsEnabled,
                          title: Text(
                            label(
                              'تفعيل التنبيهات القريبة',
                              'Enable nearby alerts',
                            ),
                          ),
                          subtitle: Text(
                            label(
                              'تنبيهات البلاغات ضمن 500 متر',
                              'Report alerts within 500 metres',
                            ),
                          ),
                          secondary: const Icon(
                            Icons.notifications_active_outlined,
                            color: AppColors.primary,
                          ),
                          onChanged: (value) {
                            setState(() {
                              _alertsEnabled = value;
                            });
                          },
                        ),
                      ),
                    ),

                    const SizedBox(height: 24),

                    FilledButton.icon(
                      onPressed: _save,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        minimumSize: const Size(0, 52),
                      ),
                      icon: const Icon(Icons.save_outlined),
                      label: Text(
                        isEditing
                            ? label('حفظ التعديلات', 'Save changes')
                            : label('حفظ المكان', 'Save place'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

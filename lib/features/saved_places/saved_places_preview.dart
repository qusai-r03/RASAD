import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import 'screens/saved_places_page.dart';
import 'screens/saved_place_editor_screen.dart';

void main() {
  runApp(SavedPlacesPreviewApp());
}

class PreviewSavedPlacesRepository
    implements SavedPlacesRepository {
  final List<SavedPlaceRecord> _places = [];

  int _nextId = 1;

  @override
  Future<List<SavedPlaceRecord>> load() async {
    return List.unmodifiable(_places);
  }

  @override
  Future<void> add(SavedPlaceDraft draft) async {
    if (_places.length >= 3) {
      throw StateError('Saved places limit reached');
    }

    _places.add(
      SavedPlaceRecord(
        id: 'preview-${_nextId++}',
        data: draft,
      ),
    );
  }

  @override
  Future<void> update(
    String id,
    SavedPlaceDraft draft,
  ) async {
    final index = _places.indexWhere(
      (place) => place.id == id,
    );

    if (index == -1) {
      throw StateError('Place not found');
    }

    _places[index] = SavedPlaceRecord(
      id: id,
      data: draft,
    );
  }

  @override
  Future<void> delete(String id) async {
    _places.removeWhere(
      (place) => place.id == id,
    );
  }
}

class SavedPlacesPreviewApp extends StatelessWidget {
  SavedPlacesPreviewApp({super.key});

  final repository = PreviewSavedPlacesRepository();

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RASD - Saved Places Preview',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
        ),
      ),
      home: Banner(
        message: 'PREVIEW',
        location: BannerLocation.topEnd,
        child: SavedPlacesPage(
          repository: repository,
          isArabic: true,
        ),
      ),
    );
  }
}
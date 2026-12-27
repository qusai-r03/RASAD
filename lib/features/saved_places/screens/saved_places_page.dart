import 'package:flutter/material.dart';

import 'saved_places_screen.dart';
import 'saved_place_editor_screen.dart';

class SavedPlaceRecord {
  final String id;
  final SavedPlaceDraft data;

  const SavedPlaceRecord({required this.id, required this.data});
}

abstract class SavedPlacesRepository {
  Future<List<SavedPlaceRecord>> load();

  Future<void> add(SavedPlaceDraft draft);

  Future<void> update(String id, SavedPlaceDraft draft);

  Future<void> delete(String id);
}

class SavedPlacesPage extends StatefulWidget {
  final SavedPlacesRepository repository;
  final bool isArabic;

  const SavedPlacesPage({
    super.key,
    required this.repository,
    this.isArabic = true,
  });

  @override
  State<SavedPlacesPage> createState() => _SavedPlacesPageState();
}

class _SavedPlacesPageState extends State<SavedPlacesPage> {
  List<SavedPlaceRecord> _places = [];

  bool _isLoading = true;
  bool _isBusy = false;
  bool _hasError = false;

  String label(String ar, String en) {
    return widget.isArabic ? ar : en;
  }

  @override
  void initState() {
    super.initState();
    _loadPlaces();
  }

  Future<void> _loadPlaces() async {
    if (!mounted) return;

    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    try {
      final places = await widget.repository.load();

      if (!mounted) return;

      setState(() {
        _places = places;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;

      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  void _showError() {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          label(
            'تعذر إكمال العملية، يرجى المحاولة مجدداً.',
            'Unable to complete the operation. Please retry.',
          ),
        ),
      ),
    );
  }

  Future<void> _addPlace() async {
    if (_isBusy || _places.length >= 3) return;

    await _openEditor();
  }

  Future<void> _openEditor({SavedPlaceRecord? existing}) async {
    if (_isBusy) return;

    setState(() => _isBusy = true);

    try {
      final draft = await Navigator.push<SavedPlaceDraft>(
        context,
        MaterialPageRoute(
          builder: (_) => SavedPlaceEditorScreen(
            initialPlace: existing?.data,
            isArabic: widget.isArabic,
          ),
        ),
      );

      if (!mounted || draft == null) return;

      if (existing == null) {
        if (_places.length >= 3) return;

        await widget.repository.add(draft);
      } else {
        await widget.repository.update(existing.id, draft);
      }

      await _loadPlaces();
    } catch (_) {
      _showError();
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  Future<void> _editPlace(SavedPlaceViewData place) async {
    if (_isBusy) return;

    final matches = _places.where((item) => item.id == place.id);

    if (matches.isEmpty) return;

    await _openEditor(existing: matches.first);
  }

  Future<void> _deletePlace(SavedPlaceViewData place) async {
    if (_isBusy) return;

    setState(() => _isBusy = true);

    try {
      await widget.repository.delete(place.id);

      await _loadPlaces();
    } catch (_) {
      _showError();
    } finally {
      if (mounted) {
        setState(() => _isBusy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SavedPlacesScreen(
      places: _places.map((place) {
        return SavedPlaceViewData(
          id: place.id,
          name: place.data.name,
          address: place.data.address,
          alertsEnabled: place.data.alertsEnabled,
        );
      }).toList(),
      isArabic: widget.isArabic,
      isLoading: _isLoading,
      isBusy: _isBusy,
      hasError: _hasError,
      onAdd: _addPlace,
      onEdit: _editPlace,
      onDelete: _deletePlace,
      onRetry: _loadPlaces,
    );
  }
}

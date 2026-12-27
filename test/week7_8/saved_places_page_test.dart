import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:city_issue_reporter/features/saved_places/screens/saved_places_page.dart';
import 'package:city_issue_reporter/features/saved_places/screens/saved_places_screen.dart';
import 'package:city_issue_reporter/features/saved_places/screens/saved_place_editor_screen.dart';

class FakeSavedPlacesRepository implements SavedPlacesRepository {
  bool shouldFail = false;

  int loadCalls = 0;
  int addCalls = 0;
  int updateCalls = 0;
  int deleteCalls = 0;

  Completer<List<SavedPlaceRecord>>? pendingLoad;

  @override
  Future<List<SavedPlaceRecord>> load() async {
    loadCalls++;

    if (shouldFail) {
      throw Exception('Loading failed');
    }

    if (pendingLoad != null) {
      return pendingLoad!.future;
    }

    return [];
  }

  @override
  Future<void> add(SavedPlaceDraft draft) async {
    addCalls++;
  }

  @override
  Future<void> update(String id, SavedPlaceDraft draft) async {
    updateCalls++;
  }

  @override
  Future<void> delete(String id) async {
    deleteCalls++;
  }
}

void main() {
  Widget buildPage(
    FakeSavedPlacesRepository repository, {
    bool isArabic = false,
  }) {
    return MaterialApp(
      home: SavedPlacesPage(repository: repository, isArabic: isArabic),
    );
  }

  SavedPlacesScreen getScreen(WidgetTester tester) {
    return tester.widget<SavedPlacesScreen>(find.byType(SavedPlacesScreen));
  }

  testWidgets('Saved places load when page opens', (tester) async {
    final repository = FakeSavedPlacesRepository();

    await tester.pumpWidget(buildPage(repository));
    await tester.pumpAndSettle();

    expect(repository.loadCalls, 1);
    expect(getScreen(tester).places, isEmpty);
    expect(getScreen(tester).isLoading, false);
    expect(getScreen(tester).hasError, false);
  });

  testWidgets('Displays loading state', (tester) async {
    final repository = FakeSavedPlacesRepository();

    repository.pendingLoad = Completer<List<SavedPlaceRecord>>();

    await tester.pumpWidget(buildPage(repository));

    expect(getScreen(tester).isLoading, true);

    repository.pendingLoad!.complete([]);

    await tester.pumpAndSettle();

    expect(getScreen(tester).isLoading, false);
  });

  testWidgets('Displays error when loading fails', (tester) async {
    final repository = FakeSavedPlacesRepository()..shouldFail = true;

    await tester.pumpWidget(buildPage(repository));
    await tester.pumpAndSettle();

    expect(getScreen(tester).hasError, true);
    expect(getScreen(tester).isLoading, false);
  });

  testWidgets('Retry reloads saved places', (tester) async {
    final repository = FakeSavedPlacesRepository()..shouldFail = true;

    await tester.pumpWidget(buildPage(repository));
    await tester.pumpAndSettle();

    repository.shouldFail = false;

    getScreen(tester).onRetry!.call();

    await tester.pumpAndSettle();

    expect(repository.loadCalls, 2);
    expect(getScreen(tester).hasError, false);
  });

  testWidgets('Arabic language is passed to screen', (tester) async {
    final repository = FakeSavedPlacesRepository();

    await tester.pumpWidget(buildPage(repository, isArabic: true));

    await tester.pumpAndSettle();

    expect(getScreen(tester).isArabic, true);
  });

  testWidgets('English language is passed to screen', (tester) async {
    final repository = FakeSavedPlacesRepository();

    await tester.pumpWidget(buildPage(repository, isArabic: false));

    await tester.pumpAndSettle();

    expect(getScreen(tester).isArabic, false);
  });

  testWidgets('Cancel adding a place does not save it', (tester) async {
    final repository = FakeSavedPlacesRepository();

    await tester.pumpWidget(buildPage(repository));
    await tester.pumpAndSettle();

    getScreen(tester).onAdd();

    await tester.pumpAndSettle();

    expect(find.byType(SavedPlaceEditorScreen), findsOneWidget);

    tester.state<NavigatorState>(find.byType(Navigator)).pop();

    await tester.pumpAndSettle();

    expect(repository.addCalls, 0);
    expect(find.byType(SavedPlacesScreen), findsOneWidget);
  });
}

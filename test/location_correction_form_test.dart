import 'package:city_issue_reporter/features/complaints/logic/complaint_review_draft.dart';
import 'package:city_issue_reporter/features/complaints/widgets/location_correction_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> mount(
    WidgetTester tester,
    Future<void> Function(ComplaintLocationCorrectionDraft) callback, {
    bool isPreview = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: LocationCorrectionForm(
              originalLatitude: 32.55,
              originalLongitude: 35.85,
              onSubmit: callback,
              isPreview: isPreview,
            ),
          ),
        ),
      ),
    );
  }

  Future<void> tap(WidgetTester tester, String key) async {
    final finder = find.byKey(Key(key));
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String key, String value) async {
    await tester.enterText(find.byKey(Key(key)), value);
  }

  testWidgets('requires a correction reason', (tester) async {
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
    });
    await enter(tester, 'corrected-latitude', '32.56');
    await tap(tester, 'submit-location');
    expect(find.text('Enter a correction reason.'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('rejects invalid latitude and longitude', (tester) async {
    await mount(tester, (_) async {});
    await enter(tester, 'corrected-latitude', '91');
    await enter(tester, 'corrected-longitude', 'NaN');
    await enter(tester, 'location-reason', 'Incorrect pin');
    await tap(tester, 'submit-location');
    expect(find.textContaining('Enter a valid coordinate'), findsNWidgets(2));
  });

  testWidgets('rejects unchanged coordinates', (tester) async {
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
    });
    await enter(tester, 'location-reason', 'Incorrect pin');
    await tap(tester, 'submit-location');
    expect(find.text('Change at least one coordinate.'), findsOneWidget);
    expect(calls, 0);
  });

  testWidgets('confirmed correction preserves original coordinates', (
    tester,
  ) async {
    ComplaintLocationCorrectionDraft? result;
    await mount(tester, (draft) async {
      result = draft;
    });
    await enter(tester, 'corrected-latitude', '32.56');
    await enter(tester, 'location-reason', '  Incorrect pin  ');
    await tap(tester, 'submit-location');
    expect(result, isNull);
    await tap(tester, 'confirm-location');
    expect(result?.latitude, 32.56);
    expect(result?.longitude, 35.85);
    expect(result?.reason, 'Incorrect pin');
    expect(find.text('Original latitude: 32.55'), findsOneWidget);
  });

  testWidgets('cancel leaves correction unsubmitted', (tester) async {
    var calls = 0;
    await mount(tester, (_) async {
      calls++;
    });
    await enter(tester, 'corrected-longitude', '35.86');
    await enter(tester, 'location-reason', 'Incorrect pin');
    await tap(tester, 'submit-location');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(calls, 0);
  });

  testWidgets('saved proposal mode labels submission as pending', (
    tester,
  ) async {
    await mount(tester, (_) async {}, isPreview: false);
    expect(
      find.textContaining('submit a proposal for geographic validation'),
      findsOneWidget,
    );
    await enter(tester, 'corrected-latitude', '32.56');
    await enter(tester, 'location-reason', 'Incorrect pin');
    await tap(tester, 'submit-location');
    await tap(tester, 'confirm-location');
    expect(
      find.text('Proposal saved — pending geographic validation.'),
      findsOneWidget,
    );
    expect(find.text('Original latitude: 32.55'), findsOneWidget);
  });

  testWidgets('failed proposal does not display success', (tester) async {
    await mount(tester, (_) async {
      throw StateError('Denied');
    }, isPreview: false);
    await enter(tester, 'corrected-latitude', '32.56');
    await enter(tester, 'location-reason', 'Incorrect pin');
    await tap(tester, 'submit-location');
    await tap(tester, 'confirm-location');
    expect(
      find.text(
        'Unable to save location proposal. Check coordinates and connection.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Denied'), findsNothing);
    expect(
      find.text('Proposal saved — pending geographic validation.'),
      findsNothing,
    );
  });
}

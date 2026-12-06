import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:city_issue_reporter/features/complaints/widgets/city_report_operations_panel.dart';

void main() {
  testWidgets('note dialog opens from expanding section and returns trimmed note', (tester) async {
    String? saved;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: ListView(children: [
      ExpansionTile(title: const Text('Employee notes'), children: [
        Builder(builder: (context) => TextButton(
          onPressed: () async {
            saved = await showDialog<String>(context: context,
              builder: (context) => const EmployeeNoteDialog());
          },
          child: const Text('Add note'),
        )),
      ]),
    ]))));
    await tester.tap(find.text('Employee notes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add note'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save note')).onPressed, isNull);
    await tester.enterText(find.byType(TextField), '  Test note  ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save note'));
    await tester.pumpAndSettle();
    expect(saved, 'Test note');
    await tester.tap(find.text('Employee notes'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

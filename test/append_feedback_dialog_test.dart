import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/file.dart';
import 'package:iris/widgets/dialogs/show_append_feedback_dialog.dart';

/// The append feedback dialog is the ONLY signal a queue append produces.
///
/// Its counters are the resolved queue totals, so a repeat append of rows the
/// queue already carries (an upsert no-op) computes `added == 0`. Listing those
/// items under "New items:" then claims work that did not happen, and the user
/// reads the unchanged counter as "the add failed".
void main() {
  Widget host(void Function(BuildContext) show) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => show(context),
              child: const Text('open'),
            ),
          ),
        ),
      );

  const appended = [
    FileItem(storageId: 's', name: 'a.mp4', uri: '/s/a.mp4', type: ContentType.video),
    FileItem(storageId: 's', name: 'b.mp4', uri: '/s/b.mp4', type: ContentType.video),
  ];

  Future<void> open(
    WidgetTester tester, {
    required int before,
    required int after,
  }) async {
    await tester.pumpWidget(host((context) => showAppendFeedbackDialog(
          context,
          appended: appended,
          beforeCount: before,
          afterCount: after,
        )));
    // Deferred l10n delegates load asynchronously.
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('a landing append shows the counts and the new names',
      (tester) async {
    await open(tester, before: 10, after: 12);

    expect(find.text('Before: 10 items'), findsOneWidget);
    expect(find.text('After: 12 items (2 new)'), findsOneWidget);
    expect(find.text('New items:'), findsOneWidget);
    expect(find.text('• a.mp4'), findsOneWidget);
    expect(find.text('• b.mp4'), findsOneWidget);
  });

  testWidgets('a repeat append says the queue did not change', (tester) async {
    await open(tester, before: 12, after: 12);

    expect(find.text('After: 12 items (0 new)'), findsOneWidget);
    expect(
      find.text(
        'The queue count did not change: the selected items are already in '
        'the queue.',
      ),
      findsOneWidget,
    );
    expect(find.text('New items:'), findsNothing);
    expect(find.text('• a.mp4'), findsNothing);
  });
}

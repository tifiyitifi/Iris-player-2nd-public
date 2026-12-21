import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/view/tab/widget/tag_lib_entry_tile.dart';
import 'package:iris/l10n/app_localizations.dart';

void main() {
  testWidgets('the pinned tag entry shows the tag count and opens the tag lib',
      (tester) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: TagLibEntryTile(
            tagCount: 3,
            onTap: () => tapped = true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Tags'), findsOneWidget);
    expect(find.text('3 tags'), findsOneWidget);
    expect(find.byIcon(Icons.sell_rounded), findsOneWidget);

    await tester.tap(find.byType(TagLibEntryTile));
    expect(tapped, isTrue);
  });
}

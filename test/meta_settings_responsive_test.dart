import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/meta_settings/view/meta_settings_page.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:drift/native.dart';

import 'helpers/sqlite3_loader.dart';

/// Dual-end guard: the metadata settings page must render on a 360px-wide
/// phone with a large font scale without a RenderFlex overflow (the legacy
/// page had no width/breakpoint handling at all). Both levels are exercised:
/// the group index and an open group detail.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  setUpAll(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
  });

  Future<void> pumpPhone(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      StoreScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: MetaSettingsPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
      '360x640 with large font renders index and detail without overflow',
      (tester) async {
    await pumpPhone(tester);
    expect(tester.takeException(), isNull,
        reason: 'the group index must not overflow at 360px / 1.3x font');

    await tester
        .tap(find.byKey(const ValueKey('settings-group-group_playback')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'the group detail must not overflow at 360px / 1.3x font');

    // Scroll the detail list to exercise below-the-fold rows.
    await tester.drag(find.byType(ListView).first, const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.arrow_back_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('General').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull,
        reason: 'General tab must not overflow at 360px / 1.3x font');
  });

  testWidgets('the keyboard inset shrinks the page without overflow',
      (tester) async {
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    addTearDown(tester.view.resetViewInsets);
    await pumpPhone(tester);
    expect(tester.takeException(), isNull,
        reason: 'the search field opening the keyboard must not overflow');

    await tester
        .tap(find.byKey(const ValueKey('settings-group-group_playback')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // The detail list stays scrollable above the keyboard.
    await tester.drag(find.byType(ListView).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/background_playback/model/enum/bg_video_layout.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/meta_settings/contributions/settings_catalog.dart';
import 'package:iris/features/meta_settings/engine/def_visibility.dart';
import 'package:iris/features/meta_settings/model/enum/settings_section.dart';
import 'package:iris/features/meta_settings/model/settings_group.dart';
import 'package:iris/features/meta_settings/view/meta_settings_page.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/widgets/popup.dart';
import 'package:provider/provider.dart';
import 'package:zustand/zustand.dart';

import 'helpers/sqlite3_loader.dart';

/// Legacy About tab queries package info at build time.
void _mockPackageInfoChannel() {
  const channel = MethodChannel('dev.fluttercommunity.plus/package_info');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(
          channel,
          (call) async => <String, dynamic>{
                'appName': 'iris',
                'packageName': 'com.test.iris',
                'version': '1.6.0',
                'buildNumber': '6',
              });
}

/// StoreScope-equivalent that does NOT dispose the global StoreLocator on
/// unmount. [StoreScope] tears it down fire-and-forget, which races the next
/// test's store writes (rows silently stop being mirrored / "Cannot add new
/// events after calling close"). Stores here live in that global locator.
Widget _providerScope(Widget child) => InheritedProvider<StoreLocator>.value(
      value: StoreLocator(),
      startListening: (InheritedContext<StoreLocator?> e, StoreLocator value) {
        final sub = value.changes.listen((_) => e.markNeedsNotifyDependents());
        return sub.cancel;
      },
      lazy: false,
      child: child,
    );

Widget _harness() => _providerScope(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: SizedBox(
            width: 480,
            // Tall enough that lazy ListViews build EVERY row of a section —
            // assertions target rows regardless of their scroll position.
            height: 2800,
            child: MetaSettingsPage(),
          ),
        ),
      ),
    );

/// Opens the group entry from the index (first level → second level).
Future<void> _openGroup(WidgetTester tester, String id) async {
  final tile = find.byKey(ValueKey('settings-group-$id'));
  await tester.ensureVisible(tile);
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

/// Returns from a group detail to the index.
Future<void> _backToIndex(WidgetTester tester) async {
  await tester.tap(find.byIcon(Icons.arrow_back_rounded));
  await tester.pumpAndSettle();
}

/// Pushes the settings page inside its real popup route (the Escape path is
/// owned by [Popup]).
Future<void> _pumpSettingsPopup(WidgetTester tester) async {
  await tester.pumpWidget(_providerScope(
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).push(Popup(
                child: const MetaSettingsPage(),
                direction: PopupDirection.right,
              )),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();
  _mockPackageInfoChannel();
  // The 副音 store loads its KV blob through secure storage; without a handler
  // the platform channel never answers and awaiting the load hangs.
  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  // SizedBox heights clamp to the surface's max height, so tests that must
  // reach rows far down a section raise the surface first.
  Future<void> useTallSurface(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(480, 2800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  // DbModule wires late-final singletons → initialize ONCE per file against
  // a single in-memory DB (row isolation across tests is not required here).
  setUpAll(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
  });

  // Load the 副音 store OUTSIDE the widget tests' fake async: a load left
  // pending inside one would overwrite the layout a test just set.
  setUp(() async {
    await useBackgroundPlaybackStore().initialized;
  });

  testWidgets(
      'renders play + general sections from metadata and reuses '
      'legacy about/dependencies tabs', (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    // Tab bar mirrors the legacy IA.
    expect(find.text('Play'), findsOneWidget);
    expect(find.text('General'), findsOneWidget);

    // Metadata rows render with localized titles from defs, one level deep.
    await _openGroup(tester, 'group_playback');
    expect(find.text('Media Kit'), findsWidgets); // player_backend enum row
  });

  testWidgets('the index opens a group and back returns to it', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-group-group_playback')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('app.playerBackend')), findsNothing,
        reason: 'the first level lists groups, not rows');

    await _openGroup(tester, 'group_playback');
    expect(find.byKey(const ValueKey('app.playerBackend')), findsOneWidget);

    await _backToIndex(tester);
    expect(find.byKey(const ValueKey('settings-group-group_playback')),
        findsOneWidget);
    expect(find.byKey(const ValueKey('app.playerBackend')), findsNothing);
  });

  testWidgets('system back steps out of a group before closing the popup',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    await _openGroup(tester, 'group_playback');
    expect(find.byKey(const ValueKey('app.playerBackend')), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-group-group_playback')),
        findsOneWidget,
        reason: 'one back step closes the group, not the settings popup');
  });

  testWidgets('escape steps out of a group before dismissing the popup',
      (tester) async {
    await _pumpSettingsPopup(tester);
    await _openGroup(tester, 'group_playback');
    expect(find.byKey(const ValueKey('app.playerBackend')), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-group-group_playback')),
        findsOneWidget,
        reason: 'escape returns to the index first');
    expect(find.byKey(const ValueKey('app.playerBackend')), findsNothing,
        reason: 'the detail is closed, the popup is still open');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MetaSettingsPage), findsNothing,
        reason: 'the second escape closes the popup');
  });

  testWidgets(
      'escape dismisses the popup when the active tab has no open group',
      (tester) async {
    await _pumpSettingsPopup(tester);
    await _openGroup(tester, 'group_playback');
    await tester.tap(find.text('About').last);
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byType(MetaSettingsPage), findsNothing,
        reason: 'a group left open in another tab must not swallow back');
  });

  testWidgets('a group entry counts its currently visible rows',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    final t = getLocalizations(tester.element(find.byType(MetaSettingsPage)));
    final group = SettingsGrouping.groupsFor(
      SettingsSection.play,
      SettingsCatalog.defs,
      isVisible: MetaSettingsPage.isRowVisible,
    ).firstWhere((g) => g.id == 'group_playback');
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('settings-group-group_playback')),
        matching: find.text(t.settings_group_items(group.defs.length)),
      ),
      findsOneWidget,
    );
  });

  testWidgets('each tab keeps its open group across tab switches',
      (tester) async {
    await useTallSurface(tester);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    await _openGroup(tester, 'group_playback');
    await tester.tap(find.text('General').last);
    await tester.pumpAndSettle();
    await _openGroup(tester, 'group_appearance');

    await tester.tap(find.text('Play').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app.playerBackend')), findsOneWidget,
        reason: 'the Play tab returns to its open group');

    await tester.tap(find.text('General').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app.language')), findsOneWidget,
        reason: 'the General tab returns to its open group');
  });

  testWidgets('search matches rows across play and general', (tester) async {
    await useTallSurface(tester);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    // Active tab is Play; a General row must still match.
    await tester.enterText(find.byType(TextField), 'language');
    await tester.pumpAndSettle();
    expect(find.text('Appearance & language'), findsWidgets);
    expect(find.text('Language'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'backend');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app.playerBackend')), findsOneWidget);

    await tester.tap(find.byIcon(Icons.clear_rounded));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('settings-group-group_playback')),
        findsOneWidget,
        reason: 'clearing the query restores the index');
  });

  testWidgets('search never reveals a row whose feature is gated',
      (tester) async {
    DefVisibility.registerKey('app.themeMode', () => false);
    addTearDown(() => DefVisibility.unregisterKey('app.themeMode'));
    await useTallSurface(tester);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'theme');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app.themeMode')), findsNothing,
        reason: 'unavailable functionality is never searchable');
  });

  testWidgets('a group that becomes empty returns to the index',
      (tester) async {
    await useTallSurface(tester);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    // The screenshots group holds one row per platform; hide the only
    // Android row while the group is open.
    await _openGroup(tester, 'group_screenshots');
    expect(find.byKey(const ValueKey('screenshot.mobileDir')), findsOneWidget);

    DefVisibility.registerKey('screenshot.mobileDir', () => false);
    addTearDown(() => DefVisibility.unregisterKey('screenshot.mobileDir'));
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('settings-group-group_screenshots')),
        findsNothing);
    expect(find.byKey(const ValueKey('settings-group-group_playback')),
        findsOneWidget);
  });

  testWidgets('toggling a boolean row mirrors the change into a DB row',
      (tester) async {
    await useTallSurface(tester);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    // Switch to the General tab first: TabBarView builds pages lazily.
    await tester.tap(find.text('General').last);
    await tester.pumpAndSettle();

    // The legacy-compat entry hosts the master gate inside its dialog
    // (requirement #5 consolidation).
    await _openGroup(tester, 'group_advanced');
    final legacyTile = find.text('Legacy compatibility');
    expect(legacyTile, findsOneWidget);
    await tester.ensureVisible(legacyTile);
    await tester.pumpAndSettle();
    await tester.tap(legacyTile);
    await tester.pumpAndSettle();

    // Polarity-agnostic single flip (install default is gate ON → tap turns
    // it OFF). Both mirror contracts are pinned: ON seeds the snapshot, OFF
    // clears it (rollback contract).
    final before = useAppStore().state.useMetadataSettings;
    await tester.tap(find.byKey(const ValueKey('legacy-gate-switch')));
    // Escape fake async so store-notification → rebuild lands on the real
    // event loop, then flush frames.
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    final after = useAppStore().state.useMetadataSettings;
    expect(after, !before, reason: 'one tap flips the master gate');

    final rows =
        await tester.runAsync(() => DbModule.metaSettingsRepo.loadRawValues());
    if (after) {
      expect(rows?['app.useMetadataSettings'], 'true',
          reason: 'gate ON mirror-seeds the full state snapshot');
    } else {
      expect(rows?['app.useMetadataSettings'], isNull,
          reason: 'gate OFF clears the mirror (rollback contract)');
    }
  });

  testWidgets('off-screen rows are lazily built (phone perf guard)',
      (tester) async {
    // Regression guard for the lazy ListView.builder: the index builds no
    // setting row, and an open group must not construct its whole tail.
    await tester.binding.setSurfaceSize(const Size(360, 640));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_providerScope(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: MetaSettingsPage()),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('app.playerBackend')), findsNothing,
        reason: 'the index renders group entries only');

    await _openGroup(tester, 'group_background_playback');
    // The group's head is built...
    expect(find.byKey(const ValueKey('background_playback.keepWarmPlayer')),
        findsOneWidget);
    // ...while its far tail is not (lazy build).
    expect(find.byKey(const ValueKey('background_playback.queueSyncMode')),
        findsNothing);
  });

  testWidgets('a gated row appears as soon as its gate input changes',
      (tester) async {
    // The section list is the unit: it must re-evaluate `DefVisibility` on its
    // own when a gate input changes. The pip anchor lives in the Sub Audio
    // group, so the detail is rendered directly.
    await tester.binding.setSurfaceSize(const Size(480, 12000));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final bg = useBackgroundPlaybackStore();
    DefVisibility.registerKey(
      'background_playback.pipAnchor',
      () => bg.state.bgVideoLayout == BgVideoLayout.pip,
    );
    addTearDown(
        () => DefVisibility.unregisterKey('background_playback.pipAnchor'));
    bg.set(bg.state.copyWith(bgVideoLayout: BgVideoLayout.fullscreen));
    addTearDown(() {
      bg.set(bg.state.copyWith(bgVideoLayout: BgVideoLayout.fullscreen));
    });

    // The list is passed as a NEW instance on every parent build (that is what
    // the page does). A `const` child would be skipped by `updateChild`, so the
    // gate below would never be re-evaluated - the regression this guards.
    Widget tree() => _providerScope(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SizedBox(
                width: 480,
                height: 12000,
                child: SettingsSectionList(
                  section: SettingsSection.play,
                  selectedGroupId: 'group_background_playback',
                  onOpenGroup: (_) {},
                  onCloseGroup: () {},
                ),
              ),
            ),
          ),
        );

    await tester.pumpWidget(tree());
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('background_playback.pipAnchor')),
      findsNothing,
      reason: 'fullscreen owns no sub-option rows',
    );

    bg.set(bg.state.copyWith(bgVideoLayout: BgVideoLayout.pip));
    await tester.pumpWidget(tree());
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('background_playback.pipAnchor')),
      findsOneWidget,
    );
  });

  testWidgets('android-only defs stay hidden on non-android platforms',
      (tester) async {
    // The host default in tests is android, so the platform is pinned to prove
    // the platform filter, not the default.
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await useTallSurface(tester);

      await tester.pumpWidget(_harness());
      await tester.pumpAndSettle();

      await _openGroup(tester, 'group_playback');
      expect(find.byKey(const ValueKey('video.desktopDisplayMode')),
          findsOneWidget);
      expect(
        find.byKey(const ValueKey('video.mobileDisplayMode')),
        findsNothing,
        reason: 'an android-only row must be filtered out on windows',
      );
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
      'every visible metadata row renders an interactive tile '
      '(no inert placeholders)', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    await useTallSurface(tester);
    try {
      final defs = SettingsCatalog.defs;

      Future<void> checkSection(String tabText, SettingsSection section) async {
        await tester.tap(find.text(tabText).last);
        await tester.pumpAndSettle();

        final groups = SettingsGrouping.groupsFor(
          section,
          defs,
          isVisible: MetaSettingsPage.isRowVisible,
        );
        final inert = <String>[];
        for (final group in groups) {
          await _openGroup(tester, group.id);
          for (final d in group.defs) {
            final rowFinder = find.byKey(ValueKey<String>(d.key));
            // Sections grow with the catalog while the harness viewport stays
            // fixed - scroll each row into view so lazily-built ListView
            // children exist before asserting on them. Target the ACTIVE
            // detail's vertical ListView explicitly: the first Scrollable
            // under the TabBarView is its horizontal PageView, which a
            // vertical drag never moves.
            await tester.scrollUntilVisible(
              rowFinder,
              300,
              scrollable: find
                  .descendant(
                    of: find.byType(ListView).hitTestable().first,
                    matching: find.byType(Scrollable),
                  )
                  .first,
            );
            await tester.pumpAndSettle();
            expect(rowFinder, findsOneWidget, reason: '${d.key} must be built');
            final tiles = find.descendant(
              of: rowFinder,
              matching: find.byWidgetPredicate(
                  (w) => w is ListTile || w is SwitchListTile),
            );
            expect(tiles, findsWidgets, reason: '${d.key} must contain a tile');

            final interactive = tester.widgetList<Widget>(tiles).any((w) =>
                    (w is SwitchListTile && w.onChanged != null) ||
                    (w is ListTile && w.onTap != null)) ||
                // Inline slider rows are interactive without any tile callback.
                find
                    .descendant(of: rowFinder, matching: find.byType(Slider))
                    .evaluate()
                    .isNotEmpty;
            if (!interactive) inert.add(d.key);
          }
          await _backToIndex(tester);
        }
        expect(inert, isEmpty,
            reason: 'inert rows mean a missing editor binding or broken '
                'generic renderer');
      }

      await tester.pumpWidget(_harness());
      await tester.pumpAndSettle();
      await checkSection('Play', SettingsSection.play);
      await checkSection('General', SettingsSection.general);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('tapping the language bound row opens its legacy dialog',
      (tester) async {
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    await tester.tap(find.text('General').last);
    await tester.pumpAndSettle();

    await _openGroup(tester, 'group_appearance');
    final languageRow = find.text('Language');
    expect(languageRow, findsOneWidget);
    // Default language is 'system' → subtitle 'System'; 'English' only exists
    // inside the dialog's radio list, so its appearance proves the dialog
    // opened.
    expect(find.text('English'), findsNothing);

    await tester.ensureVisible(languageRow);
    await tester.pumpAndSettle();
    await tester.tap(languageRow);
    await tester.pumpAndSettle();

    expect(find.text('English'), findsWidgets);
  });

  testWidgets('tapping the switch control itself also mirrors into DB',
      (tester) async {
    await useTallSurface(tester);
    await tester.pumpWidget(_harness());
    await tester.pumpAndSettle();

    await tester.tap(find.text('General').last);
    await tester.pumpAndSettle();

    // Open the legacy-compat dialog and target the gate switch precisely.
    await _openGroup(tester, 'group_advanced');
    final legacyTile = find.text('Legacy compatibility');
    await tester.ensureVisible(legacyTile);
    await tester.pumpAndSettle();
    await tester.tap(legacyTile);
    await tester.pumpAndSettle();

    final gateSwitch = find.descendant(
      of: find.byKey(const ValueKey('legacy-gate-switch')),
      matching: find.byType(Switch),
    );
    expect(gateSwitch, findsOneWidget);
    final before = useAppStore().state.useMetadataSettings;

    await tester.tap(gateSwitch.first);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();

    final after = !before;
    expect(useAppStore().state.useMetadataSettings, after);
    if (after) {
      final rows = await tester
          .runAsync(() => DbModule.metaSettingsRepo.loadRawValues());
      expect(rows?['app.useMetadataSettings'], 'true');
    } else {
      // v2 engine contract: disabling the gate CLEARS the mirror (the forced
      // blob write already carried the reverse export).
      expect(
        await tester.runAsync(() => DbModule.metaSettingsRepo.hasAnyValue()),
        isFalse,
      );
    }
  });
}

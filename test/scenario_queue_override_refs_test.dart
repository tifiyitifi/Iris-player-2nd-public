import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_zustand/flutter_zustand.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/coordinator/scenario_browser.dart';
import 'package:iris/features/scenario_playback/view/coordinator/scenario_browser_store.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/widgets/popup.dart';

import 'helpers/sqlite3_loader.dart';

/// Two surfaces of the SAME target (the always-on dock and the floating queue
/// popup, both foreground) share one queue-override slot. Unmounting one must
/// not clear the other's page: the slot lives until the LAST holder leaves.
/// Opening the second surface joins the shared page instead of resetting it.
void main() {
  group('ScenarioBrowserStore queueOverride holders', () {
    test('the slot lives until the last holder leaves', () {
      final store = ScenarioBrowserStore();
      store.acquireQueueOverride();
      expect(store.queueOverrideMode(), ScenarioBrowserMode.queue);
      store.acquireQueueOverride();
      store.setQueueOverrideMode(ScenarioBrowserMode.sources);

      store.releaseQueueOverride();
      expect(store.queueOverrideActive(), isTrue);
      expect(store.queueOverrideMode(), ScenarioBrowserMode.sources);

      store.releaseQueueOverride();
      expect(store.queueOverrideActive(), isFalse);
      expect(store.queueOverrideMode(), isNull);
    });

    test('a second holder joins the shared page instead of resetting it', () {
      final store = ScenarioBrowserStore();
      store.acquireQueueOverride();
      store.setQueueOverrideMode(ScenarioBrowserMode.sources);

      store.acquireQueueOverride();

      expect(store.queueOverrideMode(), ScenarioBrowserMode.sources);
    });

    test('a release with no holder is a no-op and does not underflow', () {
      final store = ScenarioBrowserStore();
      store.setQueueOverrideMode(ScenarioBrowserMode.browse);

      store.releaseQueueOverride();

      expect(store.queueOverrideMode(), ScenarioBrowserMode.browse);
    });

    test('resetQueueOverride clears the holders too', () {
      final store = ScenarioBrowserStore();
      store.acquireQueueOverride();
      store.acquireQueueOverride();
      store.resetQueueOverride();

      store.releaseQueueOverride();
      expect(store.queueOverrideActive(), isFalse);

      store.acquireQueueOverride();
      expect(store.queueOverrideMode(), ScenarioBrowserMode.queue);
    });
  });

  group('ScenarioBrowser queue-override holders', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    ensureSqlite3Loaded();

    const secureStorageChannel =
        MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

    late AppDatabase db;

    setUpAll(() async {
      db = AppDatabase(NativeDatabase.memory());
      await DbModule.init(db);
      usePlaybackScenarioStore();
      await usePlaybackScenarioStore().initialized;
      await runZonedGuarded(() async {
        usePlayQueueStore();
        await usePlayQueueStore().initialized;
        useAppStore();
        await useAppStore().initialized;
        useStorageStore();
        await useStorageStore().initialized;
      }, (Object e, StackTrace st) {});
    });

    tearDownAll(() async {
      // The mounted queue page starts a resolve inside the widget-test zone
      // that never gets pumped to completion; a bare close waits on it.
      await db.close().timeout(const Duration(seconds: 2), onTimeout: () {});
    });

    setUp(() {
      useScenarioBrowserStore()
        ..resetQueueOverride()
        ..setMode(ScenarioBrowserMode.queue);
    });

    Widget wrap(Widget child) => StoreScope(
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: child),
          ),
        );

    Widget browser(String key) => ScenarioBrowser(
          key: ValueKey(key),
          direction: PopupDirection.right,
          modeQueueOverride: true,
        );

    // Localizations load asynchronously; a bounded pump builds the home page
    // without waiting for the data source's own async work to quiesce.
    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 20));
      }
    }

    testWidgets('unmounting one surface keeps the other surface slot',
        (tester) async {
      final store = useScenarioBrowserStore();
      await tester.pumpWidget(wrap(Column(children: [browser('dock')])));
      await settle(tester);
      expect(find.byType(ScenarioBrowser), findsOneWidget);
      expect(store.queueOverrideMode(), ScenarioBrowserMode.queue);

      // The floating popup mounts while the dock is already mounted.
      await tester.pumpWidget(
          wrap(Column(children: [browser('dock'), browser('popup')])));
      await settle(tester);
      expect(find.byType(ScenarioBrowser), findsNWidgets(2));
      expect(store.queueOverrideMode(), ScenarioBrowserMode.queue);

      // Close the popup: the dock's shared slot must survive the unmount.
      await tester.pumpWidget(wrap(Column(children: [browser('dock')])));
      await settle(tester);
      expect(store.queueOverrideActive(), isTrue);
      expect(store.queueOverrideMode(), ScenarioBrowserMode.queue);

      // Close the dock: now the last holder left, the slot is cleared.
      await tester.pumpWidget(wrap(const SizedBox.shrink()));
      await settle(tester);
      expect(store.queueOverrideActive(), isFalse);
      expect(store.queueOverrideMode(), isNull);
    });
  });
}

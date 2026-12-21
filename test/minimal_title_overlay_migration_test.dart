import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/meta_settings/bridge/state_bridge.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/models/store/title_overlay_config.dart';
import 'package:iris/pages/player/overlays/overlay_part/title_overlay.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/utils/app_instance.dart';

/// The minimal overlay title as it shipped before the media name was hidden:
/// every visibility flag at its default.
const TitleOverlayConfig _legacyMinimal = TitleOverlayConfig(
  showAppIcon: false,
  fontSize: 16,
);

/// A user-customized config (what the connected phone carries: media name
/// off, a smaller font).
const TitleOverlayConfig _customized = TitleOverlayConfig(
  showAppIcon: false,
  showMediaName: false,
  fontSize: 12,
);

Widget _titleHarness(TitleOverlayConfig config) {
  return MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: TitleOverlayView(
        config: config,
        title: 'a.mp4',
        queueIndex: null,
      ),
    ),
  );
}

final Finder _timeText = find.byWidgetPredicate(
  (w) => w is Text && RegExp(r'^\d{2}:\d{2}$').hasMatch(w.data ?? ''),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('minimal title defaults', () {
    test('the minimal default hides the media name', () {
      expect(kDefaultMinimalTitleConfig.showMediaName, isFalse);
      expect(kDefaultMinimalTitleConfig.showTime, isTrue,
          reason: 'only the title is hidden; the indicators stay');
      expect(const AppState().minimalTitleConfig, kDefaultMinimalTitleConfig,
          reason: 'the AppState default IS the shared constant');
    });

    testWidgets('the media name is not rendered under the minimal default',
        (tester) async {
      await tester.pumpWidget(_titleHarness(kDefaultMinimalTitleConfig));
      await tester.pumpAndSettle();
      expect(find.text('a.mp4'), findsNothing);
      expect(_timeText, findsOneWidget);
    });

    testWidgets('an explicit media-name choice still renders it',
        (tester) async {
      await tester.pumpWidget(
        _titleHarness(kDefaultMinimalTitleConfig.copyWith(showMediaName: true)),
      );
      await tester.pumpAndSettle();
      expect(find.text('a.mp4'), findsOneWidget);
    });
  });

  group('migrateMinimalTitleConfig', () {
    test('a stored old default hides the media name and keeps its font size',
        () {
      final result = migrateMinimalTitleConfig(
        config: _legacyMinimal.copyWith(fontSize: 20),
        alreadyMigrated: false,
      );

      expect(result.migrated, isTrue);
      expect(result.config.showMediaName, isFalse);
      expect(result.config.fontSize, 20,
          reason: 'font size is not "what is displayed" - it survives');
      expect(result.config.showTime, isTrue);
      expect(result.config.showBattery, isTrue);
      expect(result.config.showQueueIndex, isTrue);
    });

    test('a customized config is preserved', () {
      for (final config in <TitleOverlayConfig>[
        _customized,
        _legacyMinimal.copyWith(showTime: false),
        _legacyMinimal.copyWith(showQueueIndex: false),
        _legacyMinimal.copyWith(showAppIcon: true),
        _legacyMinimal.copyWith(showBattery: false),
        _legacyMinimal.copyWith(showMediaName: false),
      ]) {
        final result = migrateMinimalTitleConfig(
          config: config,
          alreadyMigrated: false,
        );
        expect(result.config, config,
            reason: 'any changed flag means the user owns this config');
        expect(result.migrated, isTrue);
      }
    });

    test('an already-migrated config is never touched', () {
      final result = migrateMinimalTitleConfig(
        config: _legacyMinimal,
        alreadyMigrated: true,
      );

      expect(result.config, _legacyMinimal);
      expect(result.migrated, isTrue);
    });
  });

  group('AppStore load', () {
    late AppDatabase db;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      await MetaSettingsModule.init(db);
      AppInstance.debugReset();
      resetKvStoreForTest();
    });

    tearDown(() async {
      AppInstance.debugReset();
      resetKvStoreForTest();
      await db.close();
    });

    AppState seedState({TitleOverlayConfig? config, bool migrated = false}) {
      return AppState(
        useMetadataSettings: true,
        minimalTitleConfig: config ?? _legacyMinimal,
        minimalTitleMigrated: migrated,
      );
    }

    Future<AppStore> loadSeededRows(AppState seed,
        {bool dropMarker = true}) async {
      final kv = MemoryKvStore();
      await kv.write(key: 'app_state', value: jsonEncode(seed.toJson()));
      setKvStoreForTest(kv);
      // An upgraded install: every row is stored EXCEPT the new marker.
      final rows = StateBridge.encodeRows(seed);
      if (dropMarker) rows.remove('app.minimalTitleMigrated');
      for (final entry in rows.entries) {
        await MetaSettingsModule.repo.saveRawValue(entry.key, entry.value);
      }
      final store = AppStore();
      await store.initialized;
      expect(store.loadOk, isTrue);
      return store;
    }

    test('a legacy blob migrates once and flips the marker', () async {
      final kv = MemoryKvStore();
      await kv.write(
        key: 'app_state',
        value: jsonEncode(seedState().copyWith(useMetadataSettings: false).toJson()),
      );
      setKvStoreForTest(kv);

      final store = AppStore();
      await store.initialized;

      expect(store.state.minimalTitleConfig.showMediaName, isFalse);
      expect(store.state.minimalTitleMigrated, isTrue);
    });

    test('metadata rows receive the migrated value on the next write',
        () async {
      final store = await loadSeededRows(seedState());
      expect(store.state.minimalTitleConfig.showMediaName, isFalse);

      await store.updateSeekStepSeconds(45);
      final rows = await MetaSettingsModule.repo.loadRawValues();
      expect(
        jsonDecode(rows['app.minimalTitleConfig']!)['showMediaName'],
        isFalse,
      );
      expect(rows['app.minimalTitleMigrated'], 'true');
    });

    test('a customized row survives the load untouched', () async {
      final store = await loadSeededRows(seedState(config: _customized));

      expect(store.state.minimalTitleConfig, _customized);
      expect(store.state.minimalTitleMigrated, isTrue);
    });

    test('saving the dialog counts as a modification', () async {
      final store = await loadSeededRows(seedState());
      // The user re-opens the dialog and saves the old default on purpose.
      await store.updateMinimalTitleConfig(_legacyMinimal);
      expect(store.state.minimalTitleMigrated, isTrue);

      // A later load must not migrate it away again: the marker is stored.
      final again = await loadSeededRows(store.state, dropMarker: false);
      expect(again.state.minimalTitleConfig, _legacyMinimal);
    });
  });
}

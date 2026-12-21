import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/meta_settings/bridge/state_bridge.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/pages/player/overlays/gesture_region_editor/gesture_editor_models.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/utils/app_instance.dart';
import 'package:iris/utils/app_paths.dart';

GestureRegion _region(
  Rect rect,
  GestureActionType action, {
  bool guard = false,
  int seconds = kDefaultTapGuardSeconds,
}) {
  return GestureRegion(
    normalizedRect: rect,
    action: GestureAction(type: action),
    suppressSingleTapAfterDoubleTap: guard,
    suppressSingleTapSeconds: seconds,
  );
}

Map<GestureIntent, GestureLayout> _layout(GestureIntent intent) {
  return {
    intent: GestureLayout(
      intent: intent,
      regions: [
        _region(const Rect.fromLTWH(0, 0, 0.5, 1), GestureActionType.seekForward),
        _region(const Rect.fromLTWH(0.5, 0, 0.5, 1), GestureActionType.playPause),
      ],
    ),
  };
}

/// A pre-feature blob: stored double-tap layout without the guard fields and
/// without the migration marker.
AppState _legacyState({
  bool migrated = false,
  bool guard = false,
  int seconds = kDefaultTapGuardSeconds,
}) {
  return AppState(
    useMetadataSettings: false,
    gestureTapGuardMigrated: migrated,
    gestureLayoutProfiles: {
      kLayoutRegionPortrait: {
        GestureIntent.doubleTap: GestureLayout(
          intent: GestureIntent.doubleTap,
          regions: [
            _region(const Rect.fromLTWH(0, 0, 0.5, 1),
                GestureActionType.seekForward,
                guard: guard, seconds: seconds),
            _region(const Rect.fromLTWH(0.5, 0, 0.5, 1),
                GestureActionType.playPause,
                guard: guard, seconds: seconds),
          ],
        ),
      },
    },
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('migrateTapGuardDefaults', () {
    test('old seek regions inherit the guard exactly once', () {
      final result = migrateTapGuardDefaults(
        profiles: {kLayoutRegion: _layout(GestureIntent.doubleTap)},
        alreadyMigrated: false,
        windowMigrated: false,
      );

      expect(result.migrated, isTrue);
      final regions =
          result.profiles[kLayoutRegion]![GestureIntent.doubleTap]!.regions;
      expect(regions.first.suppressSingleTapAfterDoubleTap, isTrue);
      expect(regions.first.suppressSingleTapSeconds, kDefaultTapGuardSeconds);
      expect(regions.last.suppressSingleTapAfterDoubleTap, isFalse,
          reason: 'playPause is not a seek cell');
    });

    test('a user-disabled seek region is never re-migrated', () {
      final disabled = {
        kLayoutRegion: {
          GestureIntent.doubleTap: GestureLayout(
            intent: GestureIntent.doubleTap,
            regions: [
              _region(const Rect.fromLTWH(0, 0, 0.5, 1),
                  GestureActionType.seekForward, guard: false),
              _region(const Rect.fromLTWH(0.5, 0, 0.5, 1),
                  GestureActionType.seekBackward, guard: false),
            ],
          ),
        },
      };

      final result = migrateTapGuardDefaults(
        profiles: disabled,
        alreadyMigrated: true,
        windowMigrated: false,
      );

      expect(result.migrated, isTrue);
      final regions =
          result.profiles[kLayoutRegion]![GestureIntent.doubleTap]!.regions;
      expect(regions.every((r) => !r.suppressSingleTapAfterDoubleTap), isTrue);
    });

    test('a zero window on a seek cell is normalized to the default', () {
      final result = migrateTapGuardDefaults(
        profiles: {
          kLayoutRegion: {
            GestureIntent.doubleTap: GestureLayout(
              intent: GestureIntent.doubleTap,
              regions: [
                _region(const Rect.fromLTWH(0, 0, 1, 1),
                    GestureActionType.seekBackward,
                    seconds: 0),
              ],
            ),
          },
        },
        alreadyMigrated: false,
        windowMigrated: false,
      );

      final region =
          result.profiles[kLayoutRegion]![GestureIntent.doubleTap]!.regions.single;
      expect(region.suppressSingleTapAfterDoubleTap, isTrue);
      expect(region.suppressSingleTapSeconds, kDefaultTapGuardSeconds);
    });

    test('non-double-tap intents are untouched', () {
      final tap = {
        GestureIntent.tap: GestureLayout(
          intent: GestureIntent.tap,
          regions: [
            _region(const Rect.fromLTWH(0, 0, 1, 1), GestureActionType.seekForward),
          ],
        ),
      };

      final result = migrateTapGuardDefaults(
        profiles: {kLayoutRegion: tap},
        alreadyMigrated: false,
        windowMigrated: false,
      );

      expect(
        result.profiles[kLayoutRegion]![GestureIntent.tap]!.regions.single
            .suppressSingleTapAfterDoubleTap,
        isFalse,
      );
    });

    test('the old ten-minute default is corrected to the new one', () {
      final result = migrateTapGuardDefaults(
        profiles: {
          kLayoutRegion: {
            GestureIntent.doubleTap: GestureLayout(
              intent: GestureIntent.doubleTap,
              regions: [
                _region(const Rect.fromLTWH(0, 0, 1, 1),
                    GestureActionType.seekForward,
                    guard: true, seconds: kLegacyTapGuardSeconds),
              ],
            ),
          },
        },
        alreadyMigrated: true,
        windowMigrated: false,
      );

      expect(result.windowMigrated, isTrue);
      final region =
          result.profiles[kLayoutRegion]![GestureIntent.doubleTap]!.regions.single;
      expect(region.suppressSingleTapSeconds, kDefaultTapGuardSeconds);
    });

    test('a custom window survives the window correction', () {
      final result = migrateTapGuardDefaults(
        profiles: {
          kLayoutRegion: {
            GestureIntent.doubleTap: GestureLayout(
              intent: GestureIntent.doubleTap,
              regions: [
                _region(const Rect.fromLTWH(0, 0, 1, 1),
                    GestureActionType.seekBackward,
                    guard: true, seconds: 300),
              ],
            ),
          },
        },
        alreadyMigrated: true,
        windowMigrated: false,
      );

      final region =
          result.profiles[kLayoutRegion]![GestureIntent.doubleTap]!.regions.single;
      expect(region.suppressSingleTapSeconds, 300);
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

    Future<AppStore> loadSeeded(AppState seed) async {
      final kv = MemoryKvStore();
      await kv.write(key: 'app_state', value: jsonEncode(seed.toJson()));
      setKvStoreForTest(kv);
      final store = AppStore();
      await store.initialized;
      expect(store.loadOk, isTrue);
      return store;
    }

    test('a legacy blob arms seek cells once and flips the marker', () async {
      final store = await loadSeeded(_legacyState());

      expect(store.state.gestureTapGuardMigrated, isTrue);
      final doubleTap = store.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      final seek = doubleTap.regions.firstWhere(
        (r) => r.action.type == GestureActionType.seekForward,
      );
      final play = doubleTap.regions.firstWhere(
        (r) => r.action.type == GestureActionType.playPause,
      );
      expect(hasActiveTapGuard(seek), isTrue);
      expect(seek.suppressSingleTapSeconds, kDefaultTapGuardSeconds);
      expect(play.suppressSingleTapAfterDoubleTap, isFalse);
    });

    test('a user-disabled seek cell survives the next load', () async {
      final store = await loadSeeded(_legacyState(migrated: true, guard: false));

      expect(store.state.gestureTapGuardMigrated, isTrue);
      expect(store.state.gestureTapGuardWindowMigrated, isTrue);
      final doubleTap = store.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      expect(
        doubleTap.regions.every((r) => !r.suppressSingleTapAfterDoubleTap),
        isTrue,
        reason: 'the marker says the one-time default already ran',
      );
    });

    test('an already-migrated blob moves the old default to ten seconds',
        () async {
      final store = await loadSeeded(_legacyState(
        migrated: true,
        guard: true,
        seconds: kLegacyTapGuardSeconds,
      ));

      expect(store.state.gestureTapGuardWindowMigrated, isTrue);
      final doubleTap = store.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      final seek = doubleTap.regions.firstWhere(
        (r) => r.action.type == GestureActionType.seekForward,
      );
      expect(seek.suppressSingleTapSeconds, kDefaultTapGuardSeconds);
    });

    /// Seeds the METADATA rows like an upgraded install whose snapshot predates
    /// the migration markers: every app.* row except the three markers (an
    /// absent row is not the same as a stored `false`).
    Future<AppStore> loadSeededRows(
      AppState seed, {
      Set<String> alsoRemove = const {},
    }) async {
      final kv = MemoryKvStore();
      await kv.write(key: 'app_state', value: jsonEncode(seed.toJson()));
      setKvStoreForTest(kv);
      final rows = StateBridge.encodeRows(seed)
        ..remove('app.gestureTapGuardMigrated')
        ..remove('app.gestureTapGuardWindowMigrated')
        ..remove('app.gestureSidePanMigrated')
        ..removeWhere((key, _) => alsoRemove.contains(key));
      for (final entry in rows.entries) {
        await MetaSettingsModule.repo.saveRawValue(entry.key, entry.value);
      }
      final store = AppStore();
      await store.initialized;
      expect(store.loadOk, isTrue);
      return store;
    }

    test('metadata rows persist the migration markers on the next write',
        () async {
      final store =
          await loadSeededRows(_legacyState().copyWith(useMetadataSettings: true));
      expect(store.state.gestureTapGuardMigrated, isTrue);
      final doubleTap = store.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      expect(
        hasActiveTapGuard(doubleTap.regions.firstWhere(
            (r) => r.action.type == GestureActionType.seekForward)),
        isTrue,
      );

      // The first user write must carry the markers into the rows; the rows
      // path is the authority once it holds values.
      await store.updateGestureIntentLayout(
        profileKey: kLayoutRegionPortrait,
        intent: GestureIntent.doubleTap,
        layout: doubleTap,
      );
      final rows = await MetaSettingsModule.repo.loadRawValues();
      expect(rows['app.gestureTapGuardMigrated'], 'true');
      expect(rows['app.gestureTapGuardWindowMigrated'], 'true');
      expect(rows['app.gestureSidePanMigrated'], 'true');
    });

    test('a portable seed keeps the migration markers diff-eligible',
        () async {
      final exeDir = await Directory.systemTemp.createTemp('iris_portable');
      addTearDown(() async {
        AppPaths.resetForTest();
        await exeDir.delete(recursive: true);
      });
      await File('${exeDir.path}\\${AppPaths.markerFileName}').create();
      await AppPaths.init(exeDirOverride: exeDir);
      expect(AppPaths.isPortable, isTrue);

      // The portable branch seeds autoResize and returns early: the baseline
      // must still be the STORED rows, or the marker writes below diff to
      // nothing and the next launch re-runs the migrations.
      final store = await loadSeededRows(
        _legacyState().copyWith(
          useMetadataSettings: true,
          autoResize: false,
        ),
        alsoRemove: {'app.autoResize'},
      );
      expect(store.state.autoResize, isTrue, reason: 'portable default');

      final doubleTap = store.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      await store.updateGestureIntentLayout(
        profileKey: kLayoutRegionPortrait,
        intent: GestureIntent.doubleTap,
        layout: doubleTap,
      );
      final rows = await MetaSettingsModule.repo.loadRawValues();
      expect(rows['app.gestureTapGuardMigrated'], 'true');
      expect(rows['app.gestureTapGuardWindowMigrated'], 'true');
      expect(rows['app.gestureSidePanMigrated'], 'true');
    });

    test('an old ten-minute window is corrected once through the rows path',
        () async {
      final seed = _legacyState(
        migrated: true,
        guard: true,
        seconds: kLegacyTapGuardSeconds,
      ).copyWith(useMetadataSettings: true);
      final kv = MemoryKvStore();
      await kv.write(key: 'app_state', value: jsonEncode(seed.toJson()));
      setKvStoreForTest(kv);
      // The first migration already ran; only the window correction is
      // pending (its marker row is absent).
      final rows = StateBridge.encodeRows(seed)
        ..remove('app.gestureTapGuardWindowMigrated')
        ..remove('app.gestureSidePanMigrated');
      for (final entry in rows.entries) {
        await MetaSettingsModule.repo.saveRawValue(entry.key, entry.value);
      }
      final store = AppStore();
      await store.initialized;
      final doubleTap = store.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      expect(
        doubleTap.regions.first.suppressSingleTapSeconds,
        kDefaultTapGuardSeconds,
      );

      await store.updateGestureIntentLayout(
        profileKey: kLayoutRegionPortrait,
        intent: GestureIntent.doubleTap,
        layout: doubleTap,
      );

      final persisted = await MetaSettingsModule.repo.loadRawValues();
      expect(persisted['app.gestureTapGuardWindowMigrated'], 'true');
      final profiles = json.decode(persisted['app.gestureLayoutProfiles']!)
          as Map<String, dynamic>;
      final regions = (profiles[kLayoutRegionPortrait]['doubleTap']
          ['regions'] as List);
      final seek = regions.firstWhere(
        (r) => (r as Map)['action']['type'] == GestureActionType.seekForward.name,
      ) as Map;
      expect(
        seek['suppressSingleTapSeconds'],
        kDefaultTapGuardSeconds,
        reason: 'the corrected window is what the rows now hold',
      );
    });

    test('a disabled seek guard survives the next metadata load', () async {
      final store =
          await loadSeededRows(_legacyState().copyWith(useMetadataSettings: true));
      await store.updateGestureIntentLayout(
        profileKey: kLayoutRegionPortrait,
        intent: GestureIntent.doubleTap,
        layout: GestureLayout(
          intent: GestureIntent.doubleTap,
          regions: [
            _region(const Rect.fromLTWH(0, 0, 0.5, 1),
                GestureActionType.seekForward,
                guard: false),
            _region(const Rect.fromLTWH(0.5, 0, 0.5, 1),
                GestureActionType.playPause),
          ],
        ),
      );

      final reloaded = AppStore();
      await reloaded.initialized;
      final doubleTap = reloaded.state
          .gestureLayoutProfiles[kLayoutRegionPortrait]![GestureIntent.doubleTap]!;
      expect(
        hasActiveTapGuard(doubleTap.regions.firstWhere(
            (r) => r.action.type == GestureActionType.seekForward)),
        isFalse,
        reason: 'the marker says the one-time default already ran',
      );
    });
  });
}

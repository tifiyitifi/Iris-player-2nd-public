import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart' show Offset, Rect;
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/models/store/gesture/gesture_layouts_left.dart';
import 'package:iris/models/store/gesture/gesture_layouts_right.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/pages/player/overlays/gesture_region_editor/gesture_editor_models.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/utils/app_instance.dart';

String _actionAt(Map<GestureIntent, GestureLayout> layouts, double x) =>
    layouts[GestureIntent.panVertical]!
        .regions
        .firstWhere((r) => r.normalizedRect.contains(Offset(x, 0.5)))
        .action
        .type
        .name;

String _profileActionAt(
  Map<String, Map<GestureIntent, GestureLayout>> profiles,
  String key,
  double x,
) =>
    _actionAt(profiles[key]!, x);

/// The vertical-pan layout the side profiles shipped before the dead-zone
/// merge, written with literal rects on purpose: it pins the historical shape
/// instead of following the constants the migration compares against.
GestureLayout _legacyRightPan() => const GestureLayout(
      intent: GestureIntent.panVertical,
      regions: [
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.00, 0, 0.40, 1),
          action: GestureAction(type: GestureActionType.none),
        ),
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.40, 0, 0.20, 1),
          action: GestureAction(type: GestureActionType.adjustBrightness),
        ),
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.60, 0, 0.20, 1),
          action: GestureAction(type: GestureActionType.adjustSeekStep),
        ),
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.80, 0, 0.20, 1),
          action: GestureAction(type: GestureActionType.adjustVolume),
        ),
      ],
    );

GestureLayout _legacyLeftPan() => const GestureLayout(
      intent: GestureIntent.panVertical,
      regions: [
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.00, 0, 0.20, 1),
          action: GestureAction(type: GestureActionType.adjustBrightness),
        ),
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.20, 0, 0.20, 1),
          action: GestureAction(type: GestureActionType.adjustSeekStep),
        ),
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.40, 0, 0.20, 1),
          action: GestureAction(type: GestureActionType.adjustVolume),
        ),
        GestureRegion(
          normalizedRect: Rect.fromLTWH(0.60, 0, 0.40, 1),
          action: GestureAction(type: GestureActionType.none),
        ),
      ],
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('side pan defaults fill the former dead zone', () {
    test('right side: the inner strip belongs to brightness', () {
      expect(_actionAt(rightSideGestureLayouts, 0.05), 'adjustBrightness');
      expect(_actionAt(rightSideGestureLayouts, 0.30), 'adjustBrightness');
      expect(_actionAt(rightSideGestureLayouts, 0.55), 'adjustBrightness');
      expect(_actionAt(rightSideGestureLayouts, 0.70), 'adjustSeekStep');
      expect(_actionAt(rightSideGestureLayouts, 0.90), 'adjustVolume');
    });

    test('left side: the inner strip belongs to volume', () {
      expect(_actionAt(leftSideGestureLayouts, 0.10), 'adjustBrightness');
      expect(_actionAt(leftSideGestureLayouts, 0.30), 'adjustSeekStep');
      expect(_actionAt(leftSideGestureLayouts, 0.50), 'adjustVolume');
      expect(_actionAt(leftSideGestureLayouts, 0.90), 'adjustVolume');
    });

    test('neither side pan keeps a none region', () {
      for (final layouts in [rightSideGestureLayouts, leftSideGestureLayouts]) {
        expect(
          layouts[GestureIntent.panVertical]!
              .regions
              .any((r) => r.action.type == GestureActionType.none),
          isFalse,
        );
      }
    });

    test('the new partitions stay grid-conformant', () {
      expect(
        isGridConformantLayout(rightSideGestureLayouts[GestureIntent.panVertical]!),
        isTrue,
      );
      expect(
        isGridConformantLayout(leftSideGestureLayouts[GestureIntent.panVertical]!),
        isTrue,
      );
    });
  });

  group('migrateSidePanPartitions', () {
    test('the old right-side default is replaced by the current one', () {
      final result = migrateSidePanPartitions(
        profiles: {
          kLayoutRegionRightSide: {
            GestureIntent.panVertical: _legacyRightPan(),
          },
        },
        alreadyMigrated: false,
      );

      expect(result.migrated, isTrue);
      expect(
        _profileActionAt(result.profiles, kLayoutRegionRightSide, 0.2),
        'adjustBrightness',
      );
      expect(
        _profileActionAt(result.profiles, kLayoutRegionRightSide, 0.5),
        'adjustBrightness',
      );
    });

    test('the old left-side default is replaced by the current one', () {
      final result = migrateSidePanPartitions(
        profiles: {
          kLayoutRegionLeftSide: {
            GestureIntent.panVertical: _legacyLeftPan(),
          },
        },
        alreadyMigrated: false,
      );

      expect(
        _profileActionAt(result.profiles, kLayoutRegionLeftSide, 0.5),
        'adjustVolume',
      );
      expect(
        _profileActionAt(result.profiles, kLayoutRegionLeftSide, 0.95),
        'adjustVolume',
      );
    });

    test('order of the stored regions does not matter', () {
      final shuffled = _legacyRightPan();
      final reversed = GestureLayout(
        intent: shuffled.intent,
        regions: shuffled.regions.reversed.toList(),
      );

      final result = migrateSidePanPartitions(
        profiles: {
          kLayoutRegionRightSide: {GestureIntent.panVertical: reversed},
        },
        alreadyMigrated: false,
      );

      expect(
        _profileActionAt(result.profiles, kLayoutRegionRightSide, 0.2),
        'adjustBrightness',
      );
    });

    test('a custom pan layout survives', () {
      final custom = GestureLayout(
        intent: GestureIntent.panVertical,
        regions: const [
          GestureRegion(
            normalizedRect: Rect.fromLTWH(0, 0, 0.5, 1),
            action: GestureAction(type: GestureActionType.adjustVolume),
          ),
          GestureRegion(
            normalizedRect: Rect.fromLTWH(0.5, 0, 0.5, 1),
            action: GestureAction(type: GestureActionType.adjustBrightness),
          ),
        ],
      );

      final result = migrateSidePanPartitions(
        profiles: {
          kLayoutRegionRightSide: {GestureIntent.panVertical: custom},
        },
        alreadyMigrated: false,
      );

      expect(
        _profileActionAt(result.profiles, kLayoutRegionRightSide, 0.2),
        'adjustVolume',
      );
    });

    test('with the marker set the old layout is left alone', () {
      final result = migrateSidePanPartitions(
        profiles: {
          kLayoutRegionRightSide: {
            GestureIntent.panVertical: _legacyRightPan(),
          },
        },
        alreadyMigrated: true,
      );

      expect(
        _profileActionAt(result.profiles, kLayoutRegionRightSide, 0.2),
        'none',
        reason: 'the one-time migration already ran',
      );
    });

    test('other intents and profiles are untouched', () {
      final tap = rightSideGestureLayouts[GestureIntent.tap]!;
      final result = migrateSidePanPartitions(
        profiles: {
          kLayoutRegionRightSide: {GestureIntent.tap: tap},
          kLayoutRegionPortrait: {
            GestureIntent.panVertical: _legacyRightPan(),
          },
        },
        alreadyMigrated: false,
      );

      expect(result.profiles[kLayoutRegionRightSide]![GestureIntent.tap], same(tap));
      expect(
        _profileActionAt(result.profiles, kLayoutRegionPortrait, 0.2),
        'none',
        reason: 'only the side profiles carry the side-pan default',
      );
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

    AppState seeded({
      bool migrated = false,
      GestureLayout? pan,
    }) =>
        AppState(
          useMetadataSettings: false,
          gestureSidePanMigrated: migrated,
          gestureLayoutProfiles: {
            kLayoutRegionRightSide: {
              GestureIntent.panVertical: pan ?? _legacyRightPan(),
            },
          },
        );

    test('a stored old default is migrated on load and the marker flips',
        () async {
      final store = await loadSeeded(seeded());

      expect(store.state.gestureSidePanMigrated, isTrue);
      expect(
        _profileActionAt(
          store.state.gestureLayoutProfiles,
          kLayoutRegionRightSide,
          0.2,
        ),
        'adjustBrightness',
      );
    });

    test('a stored custom layout survives and the marker still flips',
        () async {
      final custom = GestureLayout(
        intent: GestureIntent.panVertical,
        regions: const [
          GestureRegion(
            normalizedRect: Rect.fromLTWH(0, 0, 1, 1),
            action: GestureAction(type: GestureActionType.adjustVolume),
          ),
        ],
      );
      final store = await loadSeeded(seeded(pan: custom));

      expect(store.state.gestureSidePanMigrated, isTrue);
      expect(
        _profileActionAt(
          store.state.gestureLayoutProfiles,
          kLayoutRegionRightSide,
          0.2,
        ),
        'adjustVolume',
      );
    });

    test('a set marker keeps the old layout', () async {
      final store = await loadSeeded(seeded(migrated: true));

      expect(
        _profileActionAt(
          store.state.gestureLayoutProfiles,
          kLayoutRegionRightSide,
          0.2,
        ),
        'none',
      );
    });
  });
}

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/bg_resource_defaults.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/meta_settings/data/value_codec.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/features/meta_settings/model/enum/setting_value_type.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/utils/app_instance.dart';

import 'helpers/sqlite3_loader.dart';

/// E: one shared marker retires the one-time resource reset. The reset forces
/// BOTH startup flags off, so a setter that writes only its own row would let
/// the other flag's pre-reset row come back on the next launch.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await MetaSettingsModule.init(db);
  });

  tearDownAll(() => db.close());

  setUp(() async {
    for (final t in const ['setting_values']) {
      await db.customStatement('DELETE FROM $t');
    }
    setKvStoreForTest(MemoryKvStore());
    AppInstance.debugReset();
  });

  tearDown(() {
    resetKvStoreForTest();
    AppInstance.debugReset();
  });

  test('opting in to one startup flag never resurrects the other', () async {
    // An upgraded install still holds the pre-reset rows, and no marker.
    await MetaSettingsModule.saveBgRow(
        'keepWarm', ValueCodec.encode(SettingValueType.bool, true)!);
    await MetaSettingsModule.saveBgRow(
        'startArmed', ValueCodec.encode(SettingValueType.bool, true)!);

    final first = BackgroundPlaybackStore();
    await first.initialized;
    expect(first.state.keepWarmPlayer, isFalse);
    expect(first.state.startArmed, isFalse,
        reason: 'without the marker both stored rows are ignored');

    // The user deliberately turns ONE of them on.
    await first.setStartArmed(true);

    // Next launch: the marker is present, so the stored rows are authoritative.
    final second = BackgroundPlaybackStore();
    await second.initialized;
    expect(second.state.startArmed, isTrue);
    expect(second.state.keepWarmPlayer, isFalse,
        reason: 'the untouched flag must keep its reset value, not its old row');
    expect(first.state.keepWarmPlayer, isFalse);
  });

  test('the marker is written with the opt-in', () async {
    final store = BackgroundPlaybackStore();
    await store.initialized;
    await store.setKeepWarmPlayer(true);
    final rows = await MetaSettingsModule.loadBgRows();
    expect(rows[kBgResourceDefaultsMarker], isNotNull);
  });

  test('a failed load never overwrites the persisted blob on dispose',
      () async {
    final kv = MemoryKvStore();
    setKvStoreForTest(kv);
    final first = BackgroundPlaybackStore();
    await first.initialized;
    await first.save(first.state.copyWith(keepWarmPlayer: true));
    final key = kv.values.keys
        .firstWhere((k) => k.contains('bg_playback_state'));
    kv.values[key] = '{not json';

    final second = BackgroundPlaybackStore();
    await second.initialized;
    expect(second.loadOk, isFalse,
        reason: 'a corrupt blob is a FAILED load, not an empty one');
    await second.dispose();

    expect(kv.values[key], '{not json',
        reason: 'dispose must not save defaults over the stored blob');
  });
}

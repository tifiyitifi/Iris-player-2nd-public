import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/engine/bg_transport_hold.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/meta_settings/meta_settings_module.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/file.dart';
import 'package:iris/store/kv/secure_kv.dart';
import 'package:iris/store/kv/use_kv_store.dart';
import 'package:iris/utils/app_instance.dart';

import 'helpers/sqlite3_loader.dart';

/// The transport hold exists to hide a queue-move-induced pause from the
/// fg/bg mirror. A jump that never lands changes nothing, so it must not arm
/// the hold: the mirror would stay suppressed until the next explicit
/// transport even though no move happened.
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

  setUp(() {
    setKvStoreForTest(MemoryKvStore());
    AppInstance.debugReset();
    BgTransportHold.instance.reset();
  });

  tearDown(() {
    resetKvStoreForTest();
    AppInstance.debugReset();
    BgTransportHold.instance.reset();
  });

  FileItem file(String key) =>
      FileItem(name: key, uri: 'file:///$key', path: <String>[key]);

  Future<BackgroundPlaybackStore> bgStore() async {
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      queue: <FileItem>[file('a'), file('b')],
      currentIndex: 0,
    ));
    return bg;
  }

  group('jumpTo', () {
    test('an out-of-range jump is ignored and never arms the hold', () async {
      final bg = await bgStore();

      expect(await bg.jumpTo(99), BgJumpOutcome.ignored);

      expect(BgTransportHold.instance.isHeld, isFalse);
    });

    test('a landing jump arms the hold', () async {
      final bg = await bgStore();

      expect(await bg.jumpTo(1), BgJumpOutcome.jumped);

      expect(BgTransportHold.instance.isHeld, isTrue);
    });
  });

  group('jumpToOccurrence', () {
    test('a row whose identity moved is refused without arming the hold',
        () async {
      final bg = await bgStore();

      final outcome = await bg.jumpToOccurrence(
        virtualIndex: 0,
        mediaKey: 'somewhere-else',
      );

      expect(outcome, BgJumpOutcome.ignored);
      expect(BgTransportHold.instance.isHeld, isFalse);
    });

    test('a landing occurrence jump arms the hold', () async {
      final bg = await bgStore();

      final outcome = await bg.jumpToOccurrence(
        virtualIndex: 1,
        mediaKey: backgroundMediaKey(file('b')),
      );

      expect(outcome, BgJumpOutcome.jumped);
      expect(BgTransportHold.instance.isHeld, isTrue);
    });
  });
}

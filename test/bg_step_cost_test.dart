import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/features/background_playback/engine/background_queue_logic.dart';
import 'package:iris/features/background_playback/services/background_scenario_pool.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/tag_play/model/enum/tag_system_kind.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/store/app_state.dart' show Repeat;
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/utils/path_conv.dart';

import 'helpers/sqlite3_loader.dart';

/// C3 acceptance: a 副音 step/jump costs at most one scenario page read (the
/// same bounded read a foreground queue page performs), never a stream walk.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  ensureSqlite3Loaded();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;

  const int count = 450; // > one window (defaultCap 400)
  final names = [
    for (var i = 0; i < count; i++)
      'n${i.toString().padLeft(4, '0')}.mp4',
  ];

  String keyOf(String name) => canonicalKey('s1', ['Anime', name].join('/'));

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await DbModule.scenarioRepo.ensureSystemPlayingScenario();
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
    await usePlaybackScenarioStore().ensureReady();
    usePlayQueueStore();
    await usePlayQueueStore().initialized;
    useAppStore();
    await useAppStore().initialized;
    useStorageStore();
    await useStorageStore().initialized;
    useAppIdentityStore();
    useBackgroundPlaybackStore();

    for (final n in names) {
      await DbModule.mediaNodesDao.insertNode(MediaNode.file(
        id: 's1:Anime/$n',
        storageId: 's1',
        path: ['Anime', n],
        name: n,
        mediaType: MediaType.video,
      ));
    }
    final tags = await DbModule.tagPlayRepo.ensureReservedTags();
    final tagId = tags
        .firstWhere(
            (t) => t.systemKind == TagSystemKind.backgroundVoiceCandidate)
        .id;
    for (var i = 0; i < names.length; i++) {
      await DbModule.tagPlayRepo.addMember(
        tagId: tagId,
        storageId: 's1',
        pathSegments: ['Anime', names[i]],
        at: DateTime.utc(2026, 1, 1).add(Duration(seconds: i)),
      );
    }
    await ensureBackgroundPlaybackWorkspace();
    await syncBackgroundWorkspaceSources();
  });

  tearDownAll(() => db.close());

  Future<BackgroundPlaybackStore> enableAtHead({
    required Repeat repeat,
  }) async {
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(
      enabled: false,
      shuffle: false,
      shuffleSeed: 0,
      bgRepeat: repeat,
      queue: const [],
      queueWindowStart: 0,
      queueTotal: 0,
      currentIndex: -1,
    ));
    final window = await BackgroundScenarioPool.shared.window();
    await bg.enableWithQueue(window.files, window: window, autoplay: false);
    usePlaybackScenarioStore().debugResolvePageForCalls = 0;
    return bg;
  }

  test('a step inside the window needs no page resolve', () async {
    final bg = await enableAtHead(repeat: Repeat.all);
    await bg.step(forward: true);
    expect(usePlaybackScenarioStore().debugResolvePageForCalls, 0);
  });

  test('a jump outside the window resolves at most one page', () async {
    final bg = await enableAtHead(repeat: Repeat.all);
    final outcome = await bg.jumpToOccurrence(
      virtualIndex: count - 1,
      mediaKey: keyOf(names[count - 1]),
      userInitiated: true,
    );
    expect(outcome, BgJumpOutcome.jumped);
    expect(usePlaybackScenarioStore().debugResolvePageForCalls,
        lessThanOrEqualTo(1));
    expect(bg.currentFile!.name, names[count - 1]);
  });

  test('a step across the window boundary resolves at most one page',
      () async {
    final bg = await enableAtHead(repeat: Repeat.all);
    await bg.jumpToOccurrence(
      virtualIndex: count - 1,
      mediaKey: keyOf(names[count - 1]),
      userInitiated: true,
    );
    usePlaybackScenarioStore().debugResolvePageForCalls = 0;
    await bg.step(forward: true);
    expect(usePlaybackScenarioStore().debugResolvePageForCalls,
        lessThanOrEqualTo(1));
    expect(bg.state.queueWindowStart, 0);
    expect(bg.currentFile!.name, names.first);
  });
}

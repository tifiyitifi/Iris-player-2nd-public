import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/bg_resolved_play.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/browser/background_queue_binding.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_actions.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/queue/paged_scenario_media_data_source.dart';
import 'package:iris/features/tag_play/model/enum/tag_system_kind.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';

import 'helpers/sqlite3_loader.dart';

/// A 副音 preview row must play on the BACKGROUND runtime. It used to borrow
/// the foreground action, which overrode the playing workspace and started the
/// foreground player - destroying what the user was watching (ADR 0034).
void main() {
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

    for (final n in ['a.mp4', 'b.mp4', 'c.mp4']) {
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
    for (final n in ['a.mp4', 'b.mp4', 'c.mp4']) {
      await DbModule.tagPlayRepo.addMember(
          tagId: tagId, storageId: 's1', pathSegments: ['Anime', n]);
    }
    // Explicit sync event: the queue resolve itself never writes sources
    // (ADR 0042).
    await ensureBackgroundPlaybackWorkspace();
    await syncBackgroundWorkspaceSources();
  });

  tearDownAll(() async {
    await db.close();
  });

  /// The resolved 副音 queue rows, in order.
  Future<List<EffectivePlaybackItem>> bgQueue() async {
    final id = (await ensureBackgroundPlaybackWorkspace()).id;
    final ds = PagedScenarioMediaDataSource(
      scenarioId: id,
      target: ScenarioSurfaceTarget.background,
      binding: BackgroundQueueBinding(scenarioId: id),
    );
    addTearDown(ds.dispose);
    await ds.fetchPage(0, ds.pageSize);
    return ds.items.cast<EffectivePlaybackItem>();
  }

  Widget harness(void Function(BuildContext) onBuild) => MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(body: Builder(builder: (context) {
          onBuild(context);
          return const SizedBox.shrink();
        })),
      );

  testWidgets('a Sub Audio preview row lands on the background runtime',
      (tester) async {
    final rows = await bgQueue();
    expect(rows, isNotEmpty);
    final item = rows[1]; // deliberately NOT the first row
    final bg = useBackgroundPlaybackStore();
    await bg.initialized;
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      queue: const [],
      queueWindowStart: 0,
      queueTotal: 0,
      currentIndex: -1,
      bgAutoPlay: false,
    ));

    final store = usePlaybackScenarioStore();
    final fgBefore = store.state.activeScenarioId;
    final sysBefore = currentPlaybackWorkspace(store)?.id;

    late BuildContext ctx;
    await tester.pumpWidget(harness((c) => ctx = c));
    await tester.pumpAndSettle();

    final outcome = await playBgResolvedItem(ctx, item);

    expect(outcome, BgResolvedPlayOutcome.played);
    expect(bg.currentFile?.name, item.media.name,
        reason: 'the tapped row is what 副音 now sounds');

    expect(store.state.activeScenarioId, fgBefore,
        reason: 'the foreground active scenario must not follow the tap');
    expect(currentPlaybackWorkspace(store)?.id, sysBefore,
        reason: 'the foreground workspace must not be overridden');
  });

  testWidgets('the foreground play action refuses a background target',
      (tester) async {
    final rows = await bgQueue();
    late BuildContext ctx;
    await tester.pumpWidget(harness((c) => ctx = c));
    await tester.pumpAndSettle();

    await expectLater(
      ScenarioPlaybackActions.playResolvedItem(
        ctx,
        store: usePlaybackScenarioStore(),
        scenarioId: rows.first.scenarioId,
        item: rows.first,
        target: ScenarioSurfaceTarget.background,
      ),
      throwsA(isA<AssertionError>()),
      reason: 'a leaked 副音 caller must fail loudly, never override the '
          'foreground workspace',
    );
  });
}

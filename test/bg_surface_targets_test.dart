import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/services/background_file_builder.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/browser/background_queue_binding.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/queue/paged_scenario_media_data_source.dart';
import 'package:iris/features/scenario_playback/view/sources/paged_scenario_preview_data_source.dart';
import 'package:iris/features/scenario_playback/view/sources/paged_scenario_sources_data_source.dart';
import 'package:iris/features/tag_play/model/enum/tag_system_kind.dart';
import 'package:iris/features/windows/desktop_keyboard/model/playlist_action.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:provider/provider.dart';
import 'package:zustand/zustand.dart';

import 'helpers/sqlite3_loader.dart';

/// Both scenario surfaces of the 副音 instance address the 副音 runtime: the
/// preview highlight reads the 副音 current file and a Sources row lands on the
/// 副音 engine (never overriding the foreground workspace).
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
    useBackgroundPlaybackStore();
    await useBackgroundPlaybackStore().initialized;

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
      await DbModule.tagPlayRepo
          .addMember(tagId: tagId, storageId: 's1', pathSegments: ['Anime', n]);
    }
    // Explicit sync event: the queue resolve itself never writes sources
    // (ADR 0042).
    await ensureBackgroundPlaybackWorkspace();
    await syncBackgroundWorkspaceSources();
  });

  tearDownAll(() async {
    await db.close();
  });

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
        home: Scaffold(
          body: Builder(builder: (context) {
            onBuild(context);
            return const SizedBox.shrink();
          }),
        ),
      );

  /// A build that can call `store.select` (needs the Zustand StoreLocator
  /// provider) — `isCurrentItem` is written for the tile build method.
  Widget selectHarness(void Function(BuildContext) onBuild) =>
      InheritedProvider<StoreLocator>.value(
        value: StoreLocator(),
        startListening:
            (InheritedContext<StoreLocator?> e, StoreLocator value) {
          final sub =
              value.changes.listen((_) => e.markNeedsNotifyDependents());
          return sub.cancel;
        },
        lazy: false,
        child: harness(onBuild),
      );

  testWidgets('a keyboard folder-sort reloads the Sub Audio window too',
      (tester) async {
    await bgQueue();
    final id = (await ensureBackgroundPlaybackWorkspace()).id;
    final binding = _CountingOrderBinding(scenarioId: id);
    addTearDown(binding.dispose);
    final ds = PagedScenarioMediaDataSource(
      scenarioId: id,
      target: ScenarioSurfaceTarget.background,
      binding: binding,
    );
    addTearDown(ds.dispose);
    await ds.fetchPage(0, ds.pageSize);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final ctx = tester.element(find.byType(Scaffold));

    final handled = await ds.handlePlaylistAction(
      ctx,
      PlaylistAction.sortByFolder,
      cursorIndex: 0,
    );

    expect(handled, isTrue);
    expect(binding.orderSyncs, 1,
        reason: 'every order write must reach the addressed runtime');
  });

  testWidgets('a Sub Audio preview highlights the 副音 current file',
      (tester) async {
    final rows = await bgQueue();
    expect(rows.length, greaterThanOrEqualTo(2));
    final media = rows[1].media;
    expect(media, isA<MediaFile>());
    final bg = useBackgroundPlaybackStore();
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      queue: [backgroundFileItemFromMediaFile(media as MediaFile)],
      currentIndex: 0,
      queueWindowStart: 0,
      queueTotal: 1,
    ));

    final id = (await ensureBackgroundPlaybackWorkspace()).id;
    final preview = PagedScenarioPreviewDataSource(
      scenarioId: id,
      onExitPreview: () {},
      target: ScenarioSurfaceTarget.background,
    );
    addTearDown(preview.dispose);

    bool? current;
    bool? other;
    await tester.pumpWidget(selectHarness((ctx) {
      current = preview.isCurrentItem(ctx, rows[1]);
      other = preview.isCurrentItem(ctx, rows[0]);
    }));
    for (var i = 0; i < 10 && current == null; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(current, isTrue,
        reason: 'the 副音 preview marks the file the 副音 runtime sounds');
    expect(other, isFalse,
        reason: 'it must not follow the foreground occurrence mirror');
  });

  testWidgets('a Sub Audio sources row plays on the background runtime',
      (tester) async {
    final rows = await bgQueue();
    expect(rows.length, greaterThanOrEqualTo(2));
    final bg = useBackgroundPlaybackStore();
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      queue: const [],
      currentIndex: -1,
      queueWindowStart: 0,
      queueTotal: 0,
    ));
    final id = (await ensureBackgroundPlaybackWorkspace()).id;
    final store = usePlaybackScenarioStore();
    final fgBefore = store.state.activeScenarioId;
    final sysBefore = currentPlaybackWorkspace(store)?.id;

    final sources = PagedScenarioSourcesDataSource(
      scenarioId: id,
      embeddedInStoragesDb: false,
      target: ScenarioSurfaceTarget.background,
    );
    addTearDown(sources.dispose);

    late BuildContext ctx;
    await tester.pumpWidget(harness((c) => ctx = c));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    final item = ScenarioManageItem(
      kind: ScenarioManageItemKind.source,
      group: ScenarioManageGroup.itemSources,
      title: rows[1].media.name,
      subtitle: '',
      sortName: rows[1].media.name,
      containerKey: 's1:/Anime',
      storageName: 's1',
      storageId: rows[1].occurrenceId.storageId,
      path: rows[1].occurrenceId.path,
      isFile: true,
    );
    expect(sources.handleItemTap(ctx, item), isTrue,
        reason: 'the source row is playable');
    // The tap fires the async landing; pump bounded frames instead of
    // pumpAndSettle (the scenario surface may keep a frame scheduled).
    for (var i = 0; i < 50 && bg.currentFile == null; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(bg.currentFile?.name, rows[1].media.name,
        reason: 'the row landed on the 副音 runtime');
    expect(store.state.activeScenarioId, fgBefore,
        reason: 'the foreground active scenario must not follow the tap');
    expect(currentPlaybackWorkspace(store)?.id, sysBefore,
        reason: 'the foreground workspace must not be overridden');
  });
}

/// Counts the order-sync calls the shared queue makes on this instance.
class _CountingOrderBinding extends BackgroundQueueBinding {
  _CountingOrderBinding({required super.scenarioId});

  int orderSyncs = 0;

  @override
  Future<void> onSurfaceOrderChanged() async {
    orderSyncs++;
  }
}

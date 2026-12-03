import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/db/dao/media_nodes_dao.dart';
import 'package:iris/features/media_library/model/db/repositories/sub/media_node_repository.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/model/db/dao/media_order_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_excludes_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_explicit_items_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_queue_index_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_shared_index_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_sources_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_states_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenarios_dao.dart';
import 'package:iris/features/scenario_playback/model/db/repositories/scenario_repository.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_explicit_item.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_source_provider.dart';
import 'package:iris/features/scenario_playback/resolver/shared_index_codec.dart';
import 'package:iris/models/db/app_database.dart';

/// The custom order as a persisted block sequence (decision 0011).
///
/// The custom queue used to have NO persisted index at all (decision 0004), so
/// every page of a large custom queue walked the whole stream. It is now stored
/// as `head blocks + middle + tail blocks`, and the two read paths must serve the
/// SAME rows, page for page, so a 50万 queue pages in O(pageSize).
void main() {
  group('custom order index', () {
    late AppDatabase db;
    late MediaNodesDao nodesDao;
    late ScenarioRepository repo;
    late ScenarioQueueIndexDao indexDao;
    late MediaOrderDao orderDao;
    late ScenarioSharedIndexDao sharedDao;
    late ScenarioExplicitItemsDao itemsDao;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      nodesDao = MediaNodesDao(db);
      itemsDao = ScenarioExplicitItemsDao(db);
      repo = ScenarioRepository(
        scenariosDao: ScenariosDao(db),
        sourcesDao: ScenarioSourcesDao(db),
        itemsDao: itemsDao,
        excludesDao: ScenarioExcludesDao(db),
        statesDao: ScenarioStatesDao(db),
      );
      indexDao = ScenarioQueueIndexDao(db);
      orderDao = MediaOrderDao(db);
      sharedDao = ScenarioSharedIndexDao(db);
    });

    tearDown(() => db.close());

    ScenarioResolver resolver() => ScenarioResolver(
          repo: repo,
          nodeRepo: MediaNodeRepository(nodesDao),
          scopedMediaTypes: () => null,
          providers: {
            ScenarioSourceKind.folder:
                FolderSourceProvider(scopedMediaTypes: () => null),
          },
          vmRulesProvider: () async => const [],
          queueIndexDao: indexDao,
          mediaOrderDao: orderDao,
          sharedIndexDao: sharedDao,
          mediaRevisionProvider: (_) async => 0,
        );

    Future<void> seedFile(String storageId, String path) async {
      final segments = path.split('/');
      await nodesDao.insertNode(MediaNode.file(
        id: '$storageId:$path',
        storageId: storageId,
        path: segments,
        parentPath: segments.length > 1
            ? segments.sublist(0, segments.length - 1).join('/')
            : null,
        name: segments.last,
        mediaType: MediaType.video,
      ));
    }

    Future<void> pin({
      required String scenarioId,
      required String storageId,
      required String path,
      required DateTime at,
      ScenarioPlacement? placement,
    }) =>
        itemsDao.upsert(ScenarioExplicitItem(
          id: 0,
          scenarioId: scenarioId,
          storageId: storageId,
          path: path,
          placement: placement,
          createdAt: at,
        ));

    /// Ages a stored source, so a test can compare its append time against the
    /// pinned explicit batches (the DB stamps `created_at` at insert time).
    Future<void> ageSource(String scenarioId, String path, DateTime at) async {
      final sources = await repo.getSources(scenarioId);
      final source = sources.firstWhere((s) => s.path == path);
      await ScenarioSourcesDao(db).upsert(source.copyWith(createdAt: at));
    }

    /// Every row the view serves, paged with [pageSize], as `storage:path`.
    Future<List<String>> allRows(
      String scenarioId, {
      required bool indexed,
      int pageSize = 2,
    }) async {
      final r = resolver();
      final out = <String>[];
      var page = 0;
      while (true) {
        final resolved = indexed
            ? await r.resolvePageIndexed(
                scenarioId: scenarioId, page: page, pageSize: pageSize)
            : await r.resolvePage(
                scenarioId: scenarioId, page: page, pageSize: pageSize);
        out.addAll([
          for (final item in resolved.items)
            '${item.media.storageId}:${item.media.path.join('/')}',
        ]);
        if ((page + 1) * pageSize >= resolved.totalItems) break;
        page++;
      }
      return out;
    }

    test('the block index serves the same rows as the walk', () async {
      for (final p in ['A/a1.mp4', 'A/a2.mp4', 'C/c1.mp4']) {
        await seedFile('st1', p);
      }
      for (final p in ['B/b1.mp4', 'B/b2.mp4', 'D/h1.mp4', 'D/h2.mp4', 'D/t1.mp4']) {
        await seedFile('st2', p);
      }
      final created = await repo.createScenario(name: 'CX');
      final scenario = created.copyWith(
        sortField: ScenarioSortField.name,
        sortDirection: SortDirection.asc,
        order: PlaybackOrder.custom,
      );
      await repo.updateScenario(scenario);
      final id = scenario.id;

      await repo.addSource(
        scenarioId: id,
        storageId: 'st1',
        path: 'A',
        placement: ScenarioPlacement.head,
      );
      await repo.addSource(scenarioId: id, storageId: 'st2', path: 'B');
      await repo.addSource(
        scenarioId: id,
        storageId: 'st1',
        path: 'C',
        placement: ScenarioPlacement.tail,
      );
      // The pinned sources are OLDER than the explicit batches, so the block
      // order is decided by the batches (0009), not by insertion order.
      await ageSource(id, 'A', DateTime(2025, 1, 1));
      await ageSource(id, 'C', DateTime(2025, 1, 1));
      // Two explicit head batches (the newer one must lead), a middle row, and a
      // tail batch.
      await pin(
        scenarioId: id,
        storageId: 'st2',
        path: 'D/h1.mp4',
        at: DateTime(2026, 1, 1),
        placement: ScenarioPlacement.head,
      );
      await pin(
        scenarioId: id,
        storageId: 'st2',
        path: 'D/h2.mp4',
        at: DateTime(2026, 2, 1),
        placement: ScenarioPlacement.head,
      );
      await pin(
        scenarioId: id,
        storageId: 'st2',
        path: 'D/t1.mp4',
        at: DateTime(2026, 1, 1),
        placement: ScenarioPlacement.tail,
      );

      final walk = await allRows(id, indexed: false);
      expect(walk, [
        'st2:D/h2.mp4',
        'st2:D/h1.mp4',
        'st1:A/a1.mp4',
        'st1:A/a2.mp4',
        'st2:B/b1.mp4',
        'st2:B/b2.mp4',
        'st1:C/c1.mp4',
        'st2:D/t1.mp4',
      ]);

      final buildId = await resolver().buildQueueIndex(id);
      expect(buildId, greaterThan(0),
          reason: 'the custom order is a block sequence now, not a refusal');

      final blobs = await sharedDao.read(buildId);
      expect(blobs, isNotNull, reason: 'the block generation must persist');
      final stored = SharedIndexCodec.decodeSlices(blobs!.slices);
      expect(stored, isA<BlocksBaseOrder>(),
          reason: 'a custom queue must store its append blocks, not one merge');

      expect(await allRows(id, indexed: true), walk,
          reason: 'the block index and the walk must page identical rows');
    });

    test('a single pinned source stores one slice block', () async {
      for (final p in ['A/a2.mp4', 'A/a1.mp4']) {
        await seedFile('st1', p);
      }
      final created = await repo.createScenario(name: 'CS');
      final scenario = created.copyWith(
        sortField: ScenarioSortField.name,
        sortDirection: SortDirection.asc,
        order: PlaybackOrder.custom,
      );
      await repo.updateScenario(scenario);
      await repo.addSource(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'A',
        placement: ScenarioPlacement.head,
      );

      final buildId = await resolver().buildQueueIndex(scenario.id);
      final blobs = await sharedDao.read(buildId);
      final stored = SharedIndexCodec.decodeSlices(blobs!.slices);
      expect(stored, isA<BlocksBaseOrder>());
      final blocks = (stored as BlocksBaseOrder).blocks;
      expect(blocks, hasLength(1));
      expect(blocks.single, isA<StoredSliceBlock>(),
          reason: 'a source block is a bitmap over the storage order');
      expect(
        await allRows(scenario.id, indexed: true),
        await allRows(scenario.id, indexed: false),
      );
    });

    test('a multi-stream middle uses the merged block read path', () async {
      for (final p in ['B/b1.mp4', 'B/b2.mp4']) {
        await seedFile('st2', p);
      }
      for (final p in ['E/e1.mp4', 'E/e2.mp4']) {
        await seedFile('st3', p);
      }
      final created = await repo.createScenario(name: 'CM');
      final scenario = created.copyWith(
        sortField: ScenarioSortField.name,
        sortDirection: SortDirection.asc,
        order: PlaybackOrder.custom,
      );
      await repo.updateScenario(scenario);
      // Two middle sources on different storages: the middle must be stored as
      // a merged block, not a single slice.
      await repo.addSource(
          scenarioId: scenario.id, storageId: 'st2', path: 'B');
      await repo.addSource(
          scenarioId: scenario.id, storageId: 'st3', path: 'E');

      final walk = await allRows(scenario.id, indexed: false);
      final buildId = await resolver().buildQueueIndex(scenario.id);
      expect(buildId, greaterThan(0));

      final blobs = await sharedDao.read(buildId);
      final stored = SharedIndexCodec.decodeSlices(blobs!.slices);
      expect(stored, isA<BlocksBaseOrder>());
      final blocks = (stored as BlocksBaseOrder).blocks;
      expect(blocks.single, isA<StoredMergedBlock>(),
          reason: 'two middle streams are one merged block');
      expect(
        await allRows(scenario.id, indexed: true),
        walk,
        reason: 'the merged-block read path must match the walk',
      );
    });
  });
}


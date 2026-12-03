import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/db/dao/media_nodes_dao.dart';
import 'package:iris/features/media_library/model/db/repositories/sub/media_node_repository.dart';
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
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_source_provider.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/dao/app_meta_dao.dart';

/// A generation is its BLOB plus the meta row every read resolves through
/// (`currentBuildId`). Publishing the meta row without its blob left the real
/// machine on `currentBuildId = <id>` with nothing to read: every page fell back
/// to the legacy walk and logged `shared index absent`, so a large custom queue
/// stayed unusably slow while looking correct. The publish is now one
/// transaction — blob, meta row, eviction — or nothing at all.
void main() {
  group('shared index publication is atomic', () {
    late AppDatabase db;
    late ScenarioRepository repo;
    late ScenarioQueueIndexDao indexDao;
    late MediaOrderDao orderDao;
    late ScenarioSharedIndexDao sharedDao;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      repo = ScenarioRepository(
        scenariosDao: ScenariosDao(db),
        sourcesDao: ScenarioSourcesDao(db),
        itemsDao: ScenarioExplicitItemsDao(db),
        excludesDao: ScenarioExcludesDao(db),
        statesDao: ScenarioStatesDao(db),
      );
      indexDao = ScenarioQueueIndexDao(db);
      orderDao = MediaOrderDao(db);
      sharedDao = ScenarioSharedIndexDao(db);
    });

    tearDown(() async {
      await db.close();
    });

    Future<void> seedMedia(int n) async {
      final dao = MediaNodesDao(db);
      for (var i = 0; i < n; i++) {
        final path = 'A/${i.toString().padLeft(4, '0')}.mp4';
        await dao.insertNode(MediaNode.file(
          id: path,
          storageId: 'st1',
          path: path.split('/'),
          parentPath: 'A',
          name: path.split('/').last,
          mediaType: MediaType.video,
          durationMs: 60000,
        ));
      }
    }

    ScenarioResolver buildResolver({
      ScenarioSharedIndexDao? shared,
      ScenarioQueueIndexDao? queueIndex,
    }) =>
        ScenarioResolver(
          repo: repo,
          nodeRepo: MediaNodeRepository(MediaNodesDao(db)),
          scopedMediaTypes: () => null,
          providers: {
            ScenarioSourceKind.folder:
                FolderSourceProvider(scopedMediaTypes: () => null),
          },
          vmRulesProvider: () async => const [],
          queueIndexDao: queueIndex ?? indexDao,
          mediaOrderDao: orderDao,
          sharedIndexDao: shared ?? sharedDao,
          mediaRevisionProvider: (_) async => 7,
        );

    Future<String> scenarioWithSource() async {
      final scenario = await repo.createScenario(name: 'Anime');
      await repo.addSource(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'A',
        recursive: true,
      );
      return scenario.id;
    }

    test('a failed blob write publishes no generation', () async {
      await seedMedia(5);
      final id = await scenarioWithSource();

      // A good generation first, with the store's signature stamp — that pair is
      // exactly what a cold start would reuse.
      final first = await buildResolver().buildQueueIndex(id);
      expect(first, greaterThan(0));
      await AppMetaDao(db)
          .write(ScenarioQueueIndexDao.signatureKey(id), 'stored-sig');
      expect(await indexDao.currentBuildId(id), first);

      // Now the blob cannot be written: nothing may be published, and the stale
      // pair (row + signature) must not survive to be reused.
      final failing = _FailingSharedIndexDao(db);
      final second = await buildResolver(shared: failing).buildQueueIndex(id);

      expect(second, 0, reason: 'a build that persists nothing is not a build');
      expect(await indexDao.currentBuildId(id), 0);
      expect(await sharedDao.count(), 0);
      expect(
          await AppMetaDao(db)
              .read(ScenarioQueueIndexDao.signatureKey(id)),
          isNull,
          reason: 'the old signature would let a cold start reuse the old rows');
    });

    test('a rolled-back publication leaves neither a blob nor a meta row',
        () async {
      await seedMedia(5);
      final id = await scenarioWithSource();

      // The blob write SUCCEEDS and the meta insert then fails: the transaction
      // is what rolls the blob back, so the failure cannot leak a generation.
      final buildId =
          await buildResolver(queueIndex: _ThrowingMetaQueueIndexDao(db))
              .buildQueueIndex(id);

      expect(buildId, 0);
      expect(await sharedDao.count(), 0,
          reason: 'the blob insert must roll back with the transaction');
      expect(await indexDao.currentBuildId(id), 0);
    });

    test('two builds racing leave a generation whose blob is present', () async {
      await seedMedia(6);
      final id = await scenarioWithSource();
      final resolver = buildResolver();

      final ids = await Future.wait([
        resolver.buildQueueIndex(id),
        resolver.buildQueueIndex(id),
      ]);
      expect(ids.every((e) => e > 0), isTrue);

      final current = await indexDao.currentBuildId(id);
      expect(current, greaterThan(0));
      expect(await sharedDao.read(current), isNotNull,
          reason: 'the surviving generation must be readable');
      expect(await sharedDao.count(), 1,
          reason: 'only the surviving generation may stay on disk');

      final page = await resolver.resolvePageIndexed(
          scenarioId: id, page: 0, pageSize: 10);
      expect(page.items, hasLength(6));
      expect(page.totalItems, 6);
    });

    test('a scenario without a wired shared index keeps no generation', () async {
      await seedMedia(3);
      final id = await scenarioWithSource();

      final first = await buildResolver().buildQueueIndex(id);
      expect(first, greaterThan(0));

      final resolver = ScenarioResolver(
        repo: repo,
        nodeRepo: MediaNodeRepository(MediaNodesDao(db)),
        scopedMediaTypes: () => null,
        providers: {
          ScenarioSourceKind.folder:
              FolderSourceProvider(scopedMediaTypes: () => null),
        },
        vmRulesProvider: () async => const [],
        queueIndexDao: indexDao,
      );
      expect(await resolver.buildQueueIndex(id), 0);
      expect(await indexDao.currentBuildId(id), 0,
          reason: 'a meta row nothing can serve is not a generation');
      expect(await indexDao.materializedScenarioIds(), isEmpty);
      // The previous blob is now unreferenced; a wired shared DAO would sweep it
      // in the same call (`_dropGeneration` -> `gcStaleGenerations`).
      expect(await sharedDao.read(first), isNotNull);
    });
  });
}

/// Fails the blob write — the failure the publish transaction must not survive
/// as a half-written generation.
class _FailingSharedIndexDao extends ScenarioSharedIndexDao {
  _FailingSharedIndexDao(super.db);

  @override
  Future<void> write(
    int buildId, {
    required int baseCount,
    required Uint8List slices,
    required Uint8List accepted,
    required Uint8List absorbed,
    required Uint8List groupRows,
    required Uint8List placeholders,
    required Uint8List occurrence,
    required Uint8List flags,
    Uint8List? elementOrder,
  }) async {
    throw StateError('blob write failed');
  }
}

/// Fails the meta insert AFTER the blob was written, so only a transaction can
/// keep the two in sync.
class _ThrowingMetaQueueIndexDao extends ScenarioQueueIndexDao {
  _ThrowingMetaQueueIndexDao(super.db);

  @override
  Future<void> writeBuildMeta({
    required String scenarioId,
    required int buildId,
    required int baseCount,
    required int entryCount,
  }) async {
    throw StateError('meta write failed');
  }
}

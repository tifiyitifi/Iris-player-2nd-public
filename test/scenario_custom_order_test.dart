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
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_explicit_item.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/enum/playback_order.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_placement.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/models/db/app_database.dart';

/// The custom order: head block + ordinary middle + tail block, each block
/// ordered by the scenario's base sort. Placements only apply while the order
/// is custom; switching to a concrete field ignores them (they stay stored).
void main() {
  group('custom order (head / middle / tail)', () {
    late AppDatabase db;
    late MediaNodesDao nodesDao;
    late ScenarioRepository repo;
    late ScenarioResolver resolver;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      nodesDao = MediaNodesDao(db);
      repo = ScenarioRepository(
        scenariosDao: ScenariosDao(db),
        sourcesDao: ScenarioSourcesDao(db),
        itemsDao: ScenarioExplicitItemsDao(db),
        excludesDao: ScenarioExcludesDao(db),
        statesDao: ScenarioStatesDao(db),
      );
      resolver = ScenarioResolver(
        repo: repo,
        nodeRepo: MediaNodeRepository(nodesDao),
        scopedMediaTypes: () => null,
        queueIndexDao: ScenarioQueueIndexDao(db),
        // The custom queue is persisted as a block sequence (decision 0011), so
        // building its generation needs the shared orders and the blob table.
        mediaOrderDao: MediaOrderDao(db),
        sharedIndexDao: ScenarioSharedIndexDao(db),
      );
    });

    tearDown(() => db.close());

    Future<void> seedFile(String path, {DateTime? modifiedAt}) async {
      final segments = path.split('/');
      await nodesDao.insertNode(MediaNode.file(
        id: path,
        storageId: 'st1',
        path: segments,
        parentPath: segments.length > 1
            ? segments.sublist(0, segments.length - 1).join('/')
            : null,
        name: segments.last,
        mediaType: MediaType.video,
        modifiedAt: modifiedAt,
      ));
    }

    /// Inserts an explicit row with an explicit append timestamp, so a test can
    /// control append recency independently of the wall clock (decision 0009).
    Future<void> pinItem(
      String scenarioId,
      String path, {
      required DateTime at,
      ScenarioPlacement? placement,
      String? batchId,
    }) =>
        ScenarioExplicitItemsDao(db).upsert(ScenarioExplicitItem(
          id: 0,
          scenarioId: scenarioId,
          batchId: batchId,
          storageId: 'st1',
          path: path,
          placement: placement,
          createdAt: at,
        ));

    Future<Scenario> newScenario({
      ScenarioSortField sortField = ScenarioSortField.name,
      SortDirection sortDirection = SortDirection.asc,
      PlaybackOrder order = PlaybackOrder.custom,
    }) async {
      final created = await repo.createScenario(name: 'C');
      final updated = created.copyWith(
        sortField: sortField,
        sortDirection: sortDirection,
        order: order,
      );
      await repo.updateScenario(updated);
      return updated;
    }

    Future<List<String>> names(Scenario scenario) async {
      final page = await resolver.resolvePage(
        scenarioId: scenario.id,
        page: 0,
        pageSize: 100,
      );
      return page.items.map((e) => e.media.name).toList();
    }

    test('head + middle + tail, each block in place', () async {
      for (final p in [
        'A/a1.mp4',
        'A/a2.mp4',
        'B/b1.mp4',
        'C/c1.mp4',
        'D/h1.mp4',
        'D/m1.mp4',
        'D/t1.mp4',
      ]) {
        await seedFile(p);
      }
      final scenario = await newScenario();
      await repo.addSource(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'A',
        placement: ScenarioPlacement.head,
      );
      await repo.addSource(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'B',
      );
      await repo.addSource(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'C',
        placement: ScenarioPlacement.tail,
      );
      // The head/tail blocks stack by append recency (decision 0009): the pinned
      // rows are stamped AFTER the sources, so they lead the head block and trail
      // the tail one. (The DB stores `created_at` per second, so a fast test must
      // give the later append a distinguishable timestamp.)
      final later = DateTime.now().add(const Duration(minutes: 1));
      await pinItem(scenario.id, 'D/h1.mp4',
          at: later, placement: ScenarioPlacement.head);
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/m1.mp4',
      );
      await pinItem(scenario.id, 'D/t1.mp4',
          at: later, placement: ScenarioPlacement.tail);

      expect(
        await names(scenario),
        ['h1.mp4', 'a1.mp4', 'a2.mp4', 'b1.mp4', 'm1.mp4', 'c1.mp4', 't1.mp4'],
      );
    });

    test('a newer head append lands above an older one', () async {
      // The reported bug: the older batch's file has the NEWER mtime, which used
      // to decide the whole head block. Append recency must win at block level.
      await seedFile('D/a.mp4', modifiedAt: DateTime(2026, 5, 1));
      await seedFile('D/z.mp4', modifiedAt: DateTime(2024, 1, 1));
      final scenario = await newScenario(
          sortField: ScenarioSortField.modifiedAt,
          sortDirection: SortDirection.desc);
      await pinItem(
        scenario.id,
        'D/a.mp4',
        at: DateTime(2026, 1, 1),
        placement: ScenarioPlacement.head,
      );
      await pinItem(
        scenario.id,
        'D/z.mp4',
        at: DateTime(2026, 6, 1),
        placement: ScenarioPlacement.head,
      );

      expect(await names(scenario), ['z.mp4', 'a.mp4']);
    });

    test('one batch id keeps a head batch in one block across seconds',
        () async {
      // A large drop inserts row by row; the stored `created_at` has second
      // precision. Without an explicit batch id, crossing a second split the
      // head batch and newest-first rotated its rows. One append = one block.
      for (final p in ['H/h1.mp4', 'H/h2.mp4', 'H/h3.mp4']) {
        await seedFile(p);
      }
      final scenario = await newScenario();
      await pinItem(scenario.id, 'H/h1.mp4',
          at: DateTime(2026, 1, 1, 0, 0, 0),
          placement: ScenarioPlacement.head,
          batchId: 'batch-1');
      await pinItem(scenario.id, 'H/h2.mp4',
          at: DateTime(2026, 1, 1, 0, 0, 2),
          placement: ScenarioPlacement.head,
          batchId: 'batch-1');
      await pinItem(scenario.id, 'H/h3.mp4',
          at: DateTime(2026, 1, 1, 0, 0, 1),
          placement: ScenarioPlacement.head,
          batchId: 'batch-1');

      expect(await names(scenario), ['h1.mp4', 'h2.mp4', 'h3.mp4']);
    });

    test('a newer tail append lands below an older one', () async {
      await seedFile('D/a.mp4', modifiedAt: DateTime(2024, 1, 1));
      await seedFile('D/z.mp4', modifiedAt: DateTime(2026, 5, 1));
      final scenario = await newScenario(
          sortField: ScenarioSortField.modifiedAt,
          sortDirection: SortDirection.desc);
      await pinItem(
        scenario.id,
        'D/a.mp4',
        at: DateTime(2026, 1, 1),
        placement: ScenarioPlacement.tail,
      );
      await pinItem(
        scenario.id,
        'D/z.mp4',
        at: DateTime(2026, 6, 1),
        placement: ScenarioPlacement.tail,
      );

      expect(await names(scenario), ['a.mp4', 'z.mp4']);
    });

    test('re-dropping a stored row onto the head makes it the newest block',
        () async {
      await seedFile('D/old.mp4');
      await seedFile('D/new.mp4');
      final scenario = await newScenario();
      await pinItem(scenario.id, 'D/old.mp4',
          at: DateTime(2026, 1, 1), placement: ScenarioPlacement.head);
      await pinItem(scenario.id, 'D/new.mp4',
          at: DateTime(2026, 6, 1), placement: ScenarioPlacement.head);
      expect(await names(scenario), ['new.mp4', 'old.mp4']);

      // The row already exists, so this is a MOVE, not an insert. It must still
      // count as a new append action, or the head drop lands below the newer
      // block (decision 0014).
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/old.mp4',
        placement: ScenarioPlacement.head,
      );

      expect(await names(scenario), ['old.mp4', 'new.mp4']);
    });

    test('a batch re-drop refreshes the append stamp too', () async {
      await seedFile('D/old.mp4');
      await seedFile('D/new.mp4');
      final scenario = await newScenario();
      await pinItem(scenario.id, 'D/old.mp4',
          at: DateTime(2026, 1, 1), placement: ScenarioPlacement.head);
      await pinItem(scenario.id, 'D/new.mp4',
          at: DateTime(2026, 6, 1), placement: ScenarioPlacement.head);

      await repo.addExplicitItems(
        scenarioId: scenario.id,
        items: [
          (
            storageId: 'st1',
            path: 'D/old.mp4',
            batchId: null,
            mediaId: null,
            uiSortKey: null,
            placement: ScenarioPlacement.head,
          ),
        ],
      );

      expect(await names(scenario), ['old.mp4', 'new.mp4']);
    });

    test('a repeat head drop is still a new append action', () async {
      await seedFile('D/old.mp4');
      await seedFile('D/new.mp4');
      final scenario = await newScenario();
      final oldAt = DateTime(2026, 1, 1);
      await pinItem(scenario.id, 'D/old.mp4',
          at: oldAt, placement: ScenarioPlacement.head);
      await pinItem(scenario.id, 'D/new.mp4',
          at: DateTime(2026, 6, 1), placement: ScenarioPlacement.head);
      expect(await names(scenario), ['new.mp4', 'old.mp4']);

      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/old.mp4',
        placement: ScenarioPlacement.head,
      );

      final stored = (await repo.getExplicitItems(scenario.id))
          .firstWhere((e) => e.path == 'D/old.mp4');
      expect(stored.createdAt, isNot(oldAt));
      expect(await names(scenario), ['old.mp4', 'new.mp4']);
    });

    test('a middle-band unpin keeps the original append recency', () async {
      await seedFile('D/old.mp4');
      final scenario = await newScenario();
      final oldAt = DateTime(2026, 1, 1);
      await pinItem(scenario.id, 'D/old.mp4',
          at: oldAt, placement: ScenarioPlacement.head);

      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/old.mp4',
        updatePlacement: true,
      );

      final stored = (await repo.getExplicitItems(scenario.id))
          .firstWhere((e) => e.path == 'D/old.mp4');
      expect(stored.placement, isNull);
      expect(stored.createdAt, oldAt);
    });

    test('re-dropping a stored source onto the head moves its block', () async {
      await seedFile('A/a1.mp4');
      await seedFile('B/b1.mp4');
      final scenario = await newScenario();
      final sourcesDao = ScenarioSourcesDao(db);
      await sourcesDao.upsert(ScenarioSource(
        id: 0,
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'A',
        placement: ScenarioPlacement.head,
        createdAt: DateTime(2026, 1, 1),
      ));
      await sourcesDao.upsert(ScenarioSource(
        id: 0,
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'B',
        placement: ScenarioPlacement.head,
        createdAt: DateTime(2026, 6, 1),
      ));
      expect(await names(scenario), ['b1.mp4', 'a1.mp4']);

      await repo.addSource(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'A',
        placement: ScenarioPlacement.head,
      );

      expect(await names(scenario), ['a1.mp4', 'b1.mp4']);
    });

    test('rows inside one batch follow the base sort', () async {
      await seedFile('D/b.mp4');
      await seedFile('D/a.mp4');
      final scenario = await newScenario();
      // One append action (same timestamp), added tail-first: the batch keeps the
      // base sort (a,b), not the add order (b,a).
      final at = DateTime(2026, 3, 1);
      await pinItem(scenario.id, 'D/b.mp4',
          at: at, placement: ScenarioPlacement.head);
      await pinItem(scenario.id, 'D/a.mp4',
          at: at, placement: ScenarioPlacement.head);

      expect(await names(scenario), ['a.mp4', 'b.mp4']);
    });

    test('switching to a concrete field ignores placements', () async {
      await seedFile('D/b.mp4');
      await seedFile('D/a.mp4');
      final scenario = await newScenario();
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/b.mp4',
        placement: ScenarioPlacement.head,
      );
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/a.mp4',
      );

      expect(await names(scenario), ['b.mp4', 'a.mp4']);

      await repo.updateScenario(
        scenario.copyWith(order: PlaybackOrder.sequential),
      );
      expect(await names(scenario), ['a.mp4', 'b.mp4']);

      // Placements are retained: switching back restores the pinned block.
      await repo.updateScenario(scenario.copyWith(order: PlaybackOrder.custom));
      expect(await names(scenario), ['b.mp4', 'a.mp4']);
    });

    test('a missing pinned file still falls to the placeholder tail', () async {
      await seedFile('D/a.mp4');
      final scenario = await newScenario();
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/missing.mp4',
        placement: ScenarioPlacement.head,
      );
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/a.mp4',
      );

      expect(await names(scenario), ['a.mp4', 'missing.mp4']);
    });

    test('the derived queue index builds for the custom order', () async {
      await seedFile('D/a.mp4');
      final scenario = await newScenario();
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/a.mp4',
      );

      // Decision 0011: the custom queue is a block sequence the index can store,
      // so it no longer refuses (decision 0004 is superseded).
      expect(await resolver.buildQueueIndex(scenario.id), greaterThan(0));
    });

    test('switching orders rebuilds the generation', () async {
      await seedFile('D/a.mp4');
      final scenario = await newScenario(order: PlaybackOrder.sequential);
      await repo.addExplicitItem(
        scenarioId: scenario.id,
        storageId: 'st1',
        path: 'D/a.mp4',
      );

      final dao = ScenarioQueueIndexDao(db);
      final sequential = await resolver.buildQueueIndex(scenario.id);
      expect(await dao.currentBuildId(scenario.id), sequential);

      await repo.updateScenario(scenario.copyWith(order: PlaybackOrder.custom));
      final custom = await resolver.buildQueueIndex(scenario.id);
      expect(custom, isNot(sequential),
          reason: 'a generation built for the previous order must never serve '
              'the new one; the signature carries the order flag');
      expect(await dao.currentBuildId(scenario.id), custom);
    });
  });
}

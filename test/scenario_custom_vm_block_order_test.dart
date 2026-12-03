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
import 'package:iris/features/virtual_media/model/domain/vm_rule.dart';
import 'package:iris/features/virtual_media/model/enum/vm_enums.dart';
import 'package:iris/models/db/app_database.dart';

/// A Virtual Media merge must not pull a pinned row out of its block
/// (decision 0013).
///
/// The persisted element permutation exists so a merged row sits where its
/// TOTALS belong. It used to be computed over the whole queue, which is a no-op
/// for a globally sorted view but destroys the custom order: the head/tail
/// blocks are not sorted by the base field, so a batch pinned to the head was
/// re-sorted into the middle of the display (the reported "dragging onto the
/// head band still does nothing").
void main() {
  group('custom block order with VM merges', () {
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

    /// One group over dir `M` (m1+m2+m3, total size 6), plus two head rows in
    /// `H` whose sizes (100/200) are LARGER than that total.
    VirtualMediaRule rule() => VirtualMediaRule(
          id: 'r1',
          name: 'R',
          matchMode: VmMatchMode.specifiedDirRecursive,
          paths: const ['M'],
          boundary: VmBoundaryMode.sameDirOnly,
          useDurationCap: false,
          useCountCap: true,
          maxItemCount: 3,
          enabled: true,
        );

    ScenarioResolver resolver({List<VirtualMediaRule> rules = const []}) =>
        ScenarioResolver(
          repo: repo,
          nodeRepo: MediaNodeRepository(nodesDao),
          scopedMediaTypes: () => null,
          providers: {
            ScenarioSourceKind.folder:
                FolderSourceProvider(scopedMediaTypes: () => null),
          },
          vmRulesProvider: () async => rules,
          queueIndexDao: indexDao,
          mediaOrderDao: orderDao,
          sharedIndexDao: sharedDao,
          mediaRevisionProvider: (_) async => 0,
        );

    Future<void> seedFile(String path, int size) async {
      final segments = path.split('/');
      await nodesDao.insertNode(MediaNode.file(
        id: 'st1:$path',
        storageId: 'st1',
        path: segments,
        parentPath: segments.length > 1
            ? segments.sublist(0, segments.length - 1).join('/')
            : null,
        name: segments.last,
        normalizedName: segments.last,
        mediaType: MediaType.video,
        sizeInBytes: size,
        // A group needs probed facts to pass preflight (the merge itself does
        // not read duration; the fixture mirrors the other VM tests).
        durationMs: 1000,
      ));
    }

    Future<void> pin(
      String scenarioId,
      String path, {
      required ScenarioPlacement placement,
      required DateTime at,
    }) =>
        itemsDao.upsert(ScenarioExplicitItem(
          id: 0,
          scenarioId: scenarioId,
          storageId: 'st1',
          path: path,
          placement: placement,
          createdAt: at,
        ));

    Future<void> ageSource(String scenarioId, String path, DateTime at) async {
      final sources = await repo.getSources(scenarioId);
      final source = sources.firstWhere((s) => s.path == path);
      await ScenarioSourcesDao(db).upsert(source.copyWith(createdAt: at));
    }

    /// Rows the view serves, paged, as `path` (+ `[merged]` for a VM row).
    Future<List<String>> allRows(
      String scenarioId, {
      required bool indexed,
      int pageSize = 2,
    }) async {
      final r = resolver(rules: [rule()]);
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
            '${item.media.path.join('/')}'
                '${item.virtualMerged ? '[merged]' : ''}',
        ]);
        if ((page + 1) * pageSize >= resolved.totalItems) break;
        page++;
      }
      return out;
    }

    test('a merged row never crosses a head/tail block', () async {
      // Middle source M: three 1/2/3-byte files merge into one 6-byte row.
      await seedFile('M/m1.mp4', 1);
      await seedFile('M/m2.mp4', 2);
      await seedFile('M/m3.mp4', 3);
      // Pinned rows are much LARGER than the group's total, so a global
      // size-ascending permutation would put the merged middle row first.
      await seedFile('H/h1.mp4', 100);
      await seedFile('H/h2.mp4', 200);
      await seedFile('T/t1.mp4', 300);

      final created = await repo.createScenario(name: 'CV');
      final scenario = created.copyWith(
        sortField: ScenarioSortField.sizeInBytes,
        sortDirection: SortDirection.asc,
        order: PlaybackOrder.custom,
      );
      await repo.updateScenario(scenario);
      final id = scenario.id;

      await repo.addSource(scenarioId: id, storageId: 'st1', path: 'M');
      await ageSource(id, 'M', DateTime(2025, 1, 1));
      await pin(
        id,
        'H/h1.mp4',
        placement: ScenarioPlacement.head,
        at: DateTime(2026, 1, 1),
      );
      await pin(
        id,
        'H/h2.mp4',
        placement: ScenarioPlacement.head,
        at: DateTime(2026, 1, 1),
      );
      await pin(
        id,
        'T/t1.mp4',
        placement: ScenarioPlacement.tail,
        at: DateTime(2026, 1, 1),
      );

      final walk = await allRows(id, indexed: false);
      expect(
          walk,
          [
            'H/h1.mp4',
            'H/h2.mp4',
            'M/m1.mp4[merged]',
            'T/t1.mp4',
          ],
          reason: 'the walk keeps head + middle + tail');

      final buildId = await resolver(rules: [rule()]).buildQueueIndex(id);
      expect(buildId, greaterThan(0));

      final blobs = await sharedDao.read(buildId);
      expect(blobs!.elementOrder, isNotNull,
          reason: 'the VM view still persists its in-block totals order');

      // The bug: the global totals sort put the 6-byte merged middle row above
      // the 100/200-byte head rows, so the head batch never led the queue.
      expect(await allRows(id, indexed: true), walk,
          reason: 'the block sequence must survive the element permutation');
    });

    test('the pinned batch leads the indexed first page', () async {
      await seedFile('M/m1.mp4', 1);
      await seedFile('M/m2.mp4', 2);
      await seedFile('M/m3.mp4', 3);
      await seedFile('H/h1.mp4', 100);

      final created = await repo.createScenario(name: 'CP');
      final scenario = created.copyWith(
        sortField: ScenarioSortField.sizeInBytes,
        sortDirection: SortDirection.asc,
        order: PlaybackOrder.custom,
      );
      await repo.updateScenario(scenario);
      final id = scenario.id;

      await repo.addSource(scenarioId: id, storageId: 'st1', path: 'M');
      await ageSource(id, 'M', DateTime(2025, 1, 1));
      await pin(
        id,
        'H/h1.mp4',
        placement: ScenarioPlacement.head,
        at: DateTime(2026, 1, 1),
      );

      await resolver(rules: [rule()]).buildQueueIndex(id);
      final page = await resolver(rules: [rule()])
          .resolvePageIndexed(scenarioId: id, page: 0, pageSize: 2);

      expect(page.items.first.media.path.join('/'), 'H/h1.mp4',
          reason: 'a head append must be row 1 of the visible queue');
      expect(page.items.first.virtualIndex, 0);
      expect(page.items.last.virtualMerged, isTrue);

      // The ordinal seek must agree with what the page shows.
      final r = resolver(rules: [rule()]);
      final tapped = await r.resolveItemAtIndex(id, 0);
      expect(tapped!.media.path.join('/'), 'H/h1.mp4');
      expect(tapped.virtualMerged, isFalse);
    });
  });
}

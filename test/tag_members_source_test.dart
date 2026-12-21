import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/enum/basic_enum.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/domain/effective_playback_item.dart';
import 'package:iris/features/scenario_playback/model/domain/playback_occurrence_id.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_sort_field.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_resolver.dart';
import 'package:iris/features/scenario_playback/resolver/scenario_source_provider.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/tag_play/services/tag_expiry_bucket.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';

import 'helpers/sqlite3_loader.dart';

void main() {
  ensureSqlite3Loaded();

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    DbModule.init(db);
    useAppStore();
    await useAppStore().initialized;
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
  });

  tearDownAll(() async {
    await db.close();
  });

  MediaFile file(String id, String storageId, String name) => MediaNode.file(
        id: id,
        storageId: storageId,
        path: [name],
        name: name,
        mediaType: MediaType.video,
      ) as MediaFile;

  TagMembersSourceProvider buildProvider({
    required Map<int, MediaNode> nodes,
    required Future<int> Function(int tagId) revision,
    Future<int> Function(String storageId)? epoch,
    List<MediaType> Function()? scope,
  }) {
    return TagMembersSourceProvider(
      memberNodeIds: (_, __) async => nodes.keys.toList(),
      nodesByIds: (ids) async => {
        for (final id in ids)
          if (nodes[id] != null) id: nodes[id]!,
      },
      membershipRevisionOf: revision,
      scopedMediaTypes:
          scope ?? () => const [MediaType.video, MediaType.audio],
      cacheEpoch: epoch,
    );
  }

  test('a media epoch or scope change invalidates the member cache', () async {
    var nodes = <int, MediaNode>{1: file('1', 's1', 'a.mp4')};
    var epoch = 1;
    var scope = <MediaType>[MediaType.video, MediaType.audio];
    final provider = TagMembersSourceProvider(
      memberNodeIds: (_, __) async => nodes.keys.toList(),
      nodesByIds: (ids) async => {
        for (final id in ids)
          if (nodes[id] != null) id: nodes[id]!,
      },
      membershipRevisionOf: (_) async => 1,
      scopedMediaTypes: () => scope,
      // The epoch is the touched STORAGE's revision: a scoped rescan only
      // advances that one (TAGS-19).
      cacheEpoch: (storageId) async {
        expect(storageId, 's1');
        return epoch;
      },
    );
    final source = ScenarioSource(
      id: 1,
      scenarioId: 'sc',
      tagId: 3,
      tagUuid: 'u3',
      storageId: 's1',
      path: '',
      recursive: true,
      sourceKind: ScenarioSourceKind.tagMembers,
    );

    final first = await provider.fetch(
      source,
      DbModule.mediaNodeRepo,
      offset: 0,
      count: 10,
      sortField: ScenarioSortField.name,
      sortDirection: SortDirection.asc,
      sourceInternalFirst: false,
    );
    expect(first.map((e) => e.name), ['a.mp4']);

    // Same revision, but a rescan replaced the node: the epoch must bust the
    // cache, or the old file would be served forever.
    nodes = <int, MediaNode>{2: file('2', 's1', 'b.mp4')};
    epoch = 2;
    final second = await provider.fetch(
      source,
      DbModule.mediaNodeRepo,
      offset: 0,
      count: 10,
      sortField: ScenarioSortField.name,
      sortDirection: SortDirection.asc,
      sourceInternalFirst: false,
    );
    expect(second.map((e) => e.name), ['b.mp4']);

    // Narrowing the scope to audio hides the video member.
    scope = <MediaType>[MediaType.audio];
    final third = await provider.fetch(
      source,
      DbModule.mediaNodeRepo,
      offset: 0,
      count: 10,
      sortField: ScenarioSortField.name,
      sortDirection: SortDirection.asc,
      sourceInternalFirst: false,
    );
    expect(third, isEmpty);
  });

  test('a rolled retention bucket invalidates the member cache', () async {
    var now = DateTime(2026, 1, 1, 10, 0, 0);
    var calls = 0;
    final provider = TagMembersSourceProvider(
      memberNodeIds: (_, __) async {
        calls++;
        return [1];
      },
      nodesByIds: (ids) async => {1: file('1', 's1', 'a.mp4')},
      membershipRevisionOf: (_) async => 1,
      scopedMediaTypes: () => const [MediaType.video, MediaType.audio],
      now: () => now,
    );
    final source = ScenarioSource(
      id: 2,
      scenarioId: 'sc',
      tagId: 3,
      tagUuid: 'u3',
      storageId: 's1',
      path: '',
      recursive: true,
      sourceKind: ScenarioSourceKind.tagMembers,
    );

    Future<List<MediaNode>> read() => provider.fetch(
          source,
          DbModule.mediaNodeRepo,
          offset: 0,
          count: 10,
          sortField: ScenarioSortField.name,
          sortDirection: SortDirection.asc,
          sourceInternalFirst: false,
        );

    await read();
    await read();
    expect(calls, 1, reason: 'within one bucket the cache holds');

    now = now.add(kTagExpiryBucket);
    await read();
    expect(calls, 2,
        reason: 'a member can expire by retention with no membership write');
  });

  test('a tag source expands per storage and resolves every member', () async {    final scenarioRepo = DbModule.scenarioRepo;
    final scenario = await scenarioRepo.createScenario(name: 'Tag members');
    final tag = await DbModule.tagPlayRepo.createTag(name: 'Members');
    await scenarioRepo.addSource(
      scenarioId: scenario.id,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: tag.id,
      tagUuid: tag.uuid,
    );

    final nodes = <int, MediaNode>{
      1: file('1', 's1', 'b.mp4'),
      2: file('2', 's1', 'a.mp4'),
      3: file('3', 's2', 'c.mp4'),
    };
    final provider = buildProvider(nodes: nodes, revision: (_) async => 1);
    // Persist the queue index so the INDEX-backed read paths (the ones that
    // reconstruct origins from node ids) are the ones under test.
    await usePlaybackScenarioStore().ensureQueueIndex(scenario.id);
    final resolver = ScenarioResolver(
      repo: scenarioRepo,
      nodeRepo: DbModule.mediaNodeRepo,
      providers: {
        ScenarioSourceKind.folder: const FolderSourceProvider(),
        ScenarioSourceKind.file: const FileSourceProvider(),
        ScenarioSourceKind.tagMembers: provider,
      },
      tagMemberStorages: (_) async => {'s1', 's2'},
      tagMembershipRevision: (_) async => 1,
      tagMemberNodeIds: (_, __) async => nodes.keys.toList(),
    );

    final page = await resolver.resolvePage(
      scenarioId: scenario.id,
      page: 0,
      pageSize: 10,
      sortField: ScenarioSortField.name,
      sortDirection: SortDirection.asc,
    );

    expect(page.items.map((e) => e.media.name), ['a.mp4', 'b.mp4', 'c.mp4']);

    // The tag source's parent row has neither storage nor path, so the origin
    // can only be attributed through the membership itself.
    final tagSourceId = (await scenarioRepo.getSources(scenario.id)).single.id;
    bool ownsTagOrigin(EffectivePlaybackItem e) => e.origins.any((o) =>
        o.sourceId == tagSourceId &&
        o.sourceKind == ScenarioSourceKind.tagMembers);
    expect(page.items.every(ownsTagOrigin), isTrue);

    // The generic collect path (tag view / preview) must expand the same way,
    // or a scenario whose content comes from a tag resolves to nothing there.
    final collected = await resolver.collectEffectiveItems(
      scenarioId: scenario.id,
    );
    expect(collected.map((e) => e.media.name), ['a.mp4', 'b.mp4', 'c.mp4']);
    expect(collected.every(ownsTagOrigin), isTrue);

    // Single-row recovery is a separate read path (the derived index stores
    // only the node id there too).
    final resolved = await resolver.resolveItemByOccurrenceFor(
      scenarioId: scenario.id,
      occurrence: const PlaybackOccurrenceId(storageId: 's1', path: 'b.mp4'),
    );
    expect(resolved, isNotNull);
    expect(ownsTagOrigin(resolved!), isTrue);
  });

  test('membership revision changes the definition signature', () async {
    final scenarioRepo = DbModule.scenarioRepo;
    final scenario = await scenarioRepo.createScenario(name: 'Tag revision');
    final tag = await DbModule.tagPlayRepo.createTag(name: 'Revision');
    await scenarioRepo.addSource(
      scenarioId: scenario.id,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: tag.id,
      tagUuid: tag.uuid,
    );

    var revision = 1;
    final resolver = ScenarioResolver(
      repo: scenarioRepo,
      nodeRepo: DbModule.mediaNodeRepo,
      providers: {
        ScenarioSourceKind.folder: const FolderSourceProvider(),
        ScenarioSourceKind.file: const FileSourceProvider(),
        ScenarioSourceKind.tagMembers: buildProvider(
          nodes: const {},
          revision: (_) async => revision,
        ),
      },
      tagMemberStorages: (_) async => {'s1'},
      tagMembershipRevision: (_) async => revision,
    );

    final before = await resolver.definitionSignatureWithStorages(scenario.id);
    revision = 2;
    final after = await resolver.definitionSignatureWithStorages(scenario.id);

    expect(before.signature, isNot(after.signature));
    expect(before.storages, contains('s1'));
    expect(after.storages, contains('s1'));
  });

  test('a rolled retention bucket changes the definition signature', () async {
    final scenarioRepo = DbModule.scenarioRepo;
    final scenario = await scenarioRepo.createScenario(name: 'Tag expiry');
    final tag = await DbModule.tagPlayRepo.createTag(name: 'Expiry');
    await scenarioRepo.addSource(
      scenarioId: scenario.id,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: tag.id,
      tagUuid: tag.uuid,
    );

    var now = DateTime(2026, 1, 1, 10, 0, 0);
    final resolver = ScenarioResolver(
      repo: scenarioRepo,
      nodeRepo: DbModule.mediaNodeRepo,
      providers: {
        ScenarioSourceKind.folder: const FolderSourceProvider(),
        ScenarioSourceKind.file: const FileSourceProvider(),
        ScenarioSourceKind.tagMembers: buildProvider(
          nodes: const {},
          revision: (_) async => 1,
        ),
      },
      tagMemberStorages: (_) async => {'s1'},
      tagMembershipRevision: (_) async => 1,
      clock: () => now,
    );

    final before = await resolver.definitionSignatureWithStorages(scenario.id);
    now = now.add(kTagExpiryBucket);
    final after = await resolver.definitionSignatureWithStorages(scenario.id);

    expect(before.signature, isNot(after.signature),
        reason: 'a member can expire by retention with no membership write');
  });
}

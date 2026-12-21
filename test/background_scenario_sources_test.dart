import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/background_playback/model/enum/background_sync_mode.dart';
import 'package:iris/features/background_playback/services/background_scenario_sources.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_excludes_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_explicit_items_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_sources_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenario_states_dao.dart';
import 'package:iris/features/scenario_playback/model/db/dao/scenarios_dao.dart';
import 'package:iris/features/scenario_playback/model/db/repositories/scenario_repository.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario_source.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/tag_play/model/db/dao/video_tag_members_dao.dart';
import 'package:iris/features/tag_play/model/db/dao/video_tag_pin_presets_dao.dart';
import 'package:iris/features/tag_play/model/db/dao/video_tag_view_states_dao.dart';
import 'package:iris/features/tag_play/model/db/dao/video_tags_dao.dart';
import 'package:iris/features/tag_play/model/db/repositories/tag_play_repository.dart';
import 'package:iris/features/tag_play/model/domain/tag_play_tag.dart';
import 'package:iris/features/tag_play/model/enum/tag_system_kind.dart';
import 'package:iris/models/db/app_database.dart';

import 'helpers/sqlite3_loader.dart';

/// 副音 is a second scenario instance: its workspace owns sources. The default
/// set is the reserved 「副音备选」 tag plus a source-level mirror of the
/// foreground workspace (ADR 0025).
void main() {
  ensureSqlite3Loaded();

  late AppDatabase db;
  late ScenarioRepository repo;
  late TagPlayRepository tagRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = ScenarioRepository(
      scenariosDao: ScenariosDao(db),
      sourcesDao: ScenarioSourcesDao(db),
      itemsDao: ScenarioExplicitItemsDao(db),
      excludesDao: ScenarioExcludesDao(db),
      statesDao: ScenarioStatesDao(db),
    );
    tagRepo = TagPlayRepository(
      tagsDao: VideoTagsDao(db),
      membersDao: VideoTagMembersDao(db),
      viewStatesDao: VideoTagViewStatesDao(db),
      presetsDao: VideoTagPinPresetsDao(db),
      db: db,
    );
  });

  tearDown(() => db.close());

  Future<TagPlayTag> reservedTag() async {
    final tags = await tagRepo.ensureReservedTags();
    return tags.firstWhere(
        (t) => t.systemKind == TagSystemKind.backgroundVoiceCandidate);
  }

  Future<String> backgroundId() async =>
      (await repo.ensureBackgroundWorkspace()).id;

  Future<String> foregroundId() async =>
      (await repo.ensureSystemPlayingScenario()).id;

  Future<List<ScenarioSource>> sources(String id) => repo.getSources(id);

  List<String> rowKeys(List<ScenarioSource> rows) => [
        for (final s in rows)
          '${s.id}:${s.storageId}|${s.path}|${s.recursive}|${s.sourceKind.name}'
              '|${s.tagId}|${s.sortOrder}',
      ];

  test('a fresh 副音 workspace gains the reserved tag source', () async {
    final tag = await reservedTag();
    final bg = await backgroundId();

    final changed = await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      reservedTag: () async => tag,
    );

    expect(changed, isTrue);
    final rows = await sources(bg);
    expect(rows, hasLength(1));
    expect(rows.single.sourceKind, ScenarioSourceKind.tagMembers);
    expect(rows.single.tagId, tag.id);
    expect(rows.single.tagUuid, tag.uuid);
  });

  test('the foreground sources are mirrored as rows', () async {
    final tag = await reservedTag();
    final other = await tagRepo.createTag(name: 'Mix');
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(
        scenarioId: fg, storageId: 's1', path: 'Anime', recursive: true);
    await repo.addSource(
        scenarioId: fg,
        storageId: 's1',
        path: 'Anime/A.mp4',
        kind: ScenarioSourceKind.file);
    await repo.addSource(
      scenarioId: fg,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: other.id,
      tagUuid: other.uuid,
    );

    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );

    final rows = await sources(bg);
    expect(rows, hasLength(4), reason: 'reserved tag + the three fg rows');
    expect(rows.first.tagId, tag.id);
    expect(
      rows.skip(1).map((s) => '${s.storageId}|${s.path}|${s.recursive}').toList(),
      ['s1|Anime|true', 's1|Anime/A.mp4|false', '||true'],
    );
    expect(rows.last.tagId, other.id);
    expect(rows.last.tagUuid, other.uuid);
  });

  test('an empty foreground leaves exactly the reserved tag', () async {
    final tag = await reservedTag();
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(scenarioId: bg, storageId: 's1', path: 'Old');

    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );

    final rows = await sources(bg);
    expect(rows, hasLength(1));
    expect(rows.single.tagId, tag.id);
  });

  test('a missing reserved tag still mirrors the foreground', () async {
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');

    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => null,
    );

    final rows = await sources(bg);
    expect(rows, hasLength(1));
    expect(rows.single.storageId, 's1');
    expect(rows.single.path, 'Anime');
  });

  test('a repeated sync writes nothing', () async {
    final tag = await reservedTag();
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');

    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );
    final before = rowKeys(await sources(bg));

    final changed = await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );

    expect(changed, isFalse);
    expect(rowKeys(await sources(bg)), before);
  });

  test('the mirror follows a foreground source change', () async {
    final tag = await reservedTag();
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');
    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );

    await repo.addSource(scenarioId: fg, storageId: 's2', path: 'Drama');
    final fgRows = await sources(fg);
    await repo.removeSource(fgRows.firstWhere((s) => s.path == 'Anime').id);

    final changed = await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );

    expect(changed, isTrue);
    final rows = await sources(bg);
    expect(rows.map((s) => s.path).where((p) => p.isNotEmpty), ['Drama']);
  });

  test('the reserved tag is mirrored at most once', () async {
    final tag = await reservedTag();
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(
      scenarioId: fg,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: tag.id,
      tagUuid: tag.uuid,
    );

    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );

    final tagRows =
        (await sources(bg)).where((s) => s.tagId == tag.id).toList();
    expect(tagRows, hasLength(1));
  });

  test('an unresolved foreground keeps the mirrored rows', () async {
    final tag = await reservedTag();
    final fg = await foregroundId();
    final bg = await backgroundId();
    await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');
    await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      foregroundScenarioId: fg,
      reservedTag: () async => tag,
    );
    final before = rowKeys(await sources(bg));

    final changed = await syncBackgroundScenarioSources(
      backgroundScenarioId: bg,
      repo: repo,
      reservedTag: () async => tag,
    );

    expect(changed, isFalse);
    expect(rowKeys(await sources(bg)), before,
        reason: 'an unresolved fg is not an empty fg: never wipe the mirror');
  });

  // ── ADR 0033: the source set is an explicit mode ──

  group('source modes', () {
    test('the default mode is tag + foreground mirror', () {
      const s = Scenario(id: 's', name: 's');
      expect(s.effectiveBackgroundSourceMode,
          BackgroundSourceMode.tagAndForeground);
      expect(s.effectiveBackgroundSyncMode, BackgroundSyncMode.automatic);
    });

    test('tagOnly drops the foreground mirror', () async {
      final tag = await reservedTag();
      final fg = await foregroundId();
      final bg = await backgroundId();
      await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');
      await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        reservedTag: () async => tag,
      );
      expect(await sources(bg), hasLength(2));

      final changed = await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        mode: BackgroundSourceMode.tagOnly,
        reservedTag: () async => tag,
      );

      expect(changed, isTrue);
      final rows = await sources(bg);
      expect(rows, hasLength(1));
      expect(rows.single.tagId, tag.id);
    });

    test('foregroundOnly drops the reserved tag', () async {
      final tag = await reservedTag();
      final fg = await foregroundId();
      final bg = await backgroundId();
      await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');

      await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        mode: BackgroundSourceMode.foregroundOnly,
        reservedTag: () async => tag,
      );

      final rows = await sources(bg);
      expect(rows, hasLength(1));
      expect(rows.single.storageId, 's1');
      expect(rows.single.tagId, isNull);
    });

    test('foregroundOnly drops a reserved tag an earlier sync created',
        () async {
      final tag = await reservedTag();
      final fg = await foregroundId();
      final bg = await backgroundId();
      await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');
      await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        reservedTag: () async => tag,
      );
      expect((await sources(bg)).any((s) => s.tagId == tag.id), isTrue);

      final changed = await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        mode: BackgroundSourceMode.foregroundOnly,
        reservedTag: () async => tag,
      );

      expect(changed, isTrue);
      final rows = await sources(bg);
      expect(rows.any((s) => s.tagId == tag.id), isFalse,
          reason: 'the mode owns the set: foregroundOnly wants no tag row');
      expect(rows.map((s) => s.storageId), ['s1']);
    });

    test('foregroundOnly without a foreground drops the tag, keeps the mirror',
        () async {
      final tag = await reservedTag();
      final fg = await foregroundId();
      final bg = await backgroundId();
      await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');
      await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        reservedTag: () async => tag,
      );

      final changed = await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        mode: BackgroundSourceMode.foregroundOnly,
        reservedTag: () async => tag,
      );

      expect(changed, isTrue);
      final rows = await sources(bg);
      expect(rows.any((s) => s.tagId == tag.id), isFalse);
      expect(rows.any((s) => s.storageId == 's1'), isTrue,
          reason: 'an unresolved foreground is not an empty one');
    });

    test('foregroundOnly without a foreground batches its removals', () async {
      final tag = await reservedTag();
      final bg = await backgroundId();
      final recording = _RecordingRepo.of(repo);
      await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: recording,
        reservedTag: () async => tag,
      );
      final tagRow = (await sources(bg)).firstWhere((s) => s.tagId == tag.id);

      recording.calls.clear();
      final changed = await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: recording,
        mode: BackgroundSourceMode.foregroundOnly,
        reservedTag: () async => tag,
      );

      expect(changed, isTrue);
      expect(recording.calls, ['transaction', 'remove:${tagRow.id}'],
          reason: 'a removal outside the transaction could leave the set '
              'half-synced when one row fails');
    });

    test('custom never writes - the user owns the rows', () async {
      final tag = await reservedTag();
      final fg = await foregroundId();
      final bg = await backgroundId();
      await repo.addSource(scenarioId: fg, storageId: 's1', path: 'Anime');
      await repo.addSource(scenarioId: bg, storageId: 's9', path: 'Own');
      final before = rowKeys(await sources(bg));

      final changed = await syncBackgroundScenarioSources(
        backgroundScenarioId: bg,
        repo: repo,
        foregroundScenarioId: fg,
        mode: BackgroundSourceMode.custom,
        reservedTag: () async => tag,
      );

      expect(changed, isFalse);
      expect(rowKeys(await sources(bg)), before);
    });
  });
}

/// Records the transactional command order of [syncBackgroundScenarioSources].
class _RecordingRepo extends ScenarioRepository {
  _RecordingRepo.of(ScenarioRepository base)
      : super(
          scenariosDao: base.scenariosDao,
          sourcesDao: base.sourcesDao,
          itemsDao: base.itemsDao,
          excludesDao: base.excludesDao,
          statesDao: base.statesDao,
        );

  final List<String> calls = [];

  @override
  Future<T> inTransaction<T>(Future<T> Function() body) {
    calls.add('transaction');
    return super.inTransaction(body);
  }

  @override
  Future<String?> removeSource(int sourceId) {
    calls.add('remove:$sourceId');
    return super.removeSource(sourceId);
  }
}

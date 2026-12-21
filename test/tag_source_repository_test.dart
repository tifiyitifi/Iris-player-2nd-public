import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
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
  });

  tearDownAll(() async {
    await db.close();
  });

  test('two tag sources coexist in one scenario and delete with the tag',
      () async {
    final scenarioRepo = DbModule.scenarioRepo;
    final tagRepo = DbModule.tagPlayRepo;
    final scenario = await scenarioRepo.createScenario(name: 'Two tags');
    final first = await tagRepo.createTag(name: 'First');
    final second = await tagRepo.createTag(name: 'Second');

    expect(first.uuid, isNotNull);
    expect(second.uuid, isNotNull);
    expect(first.uuid, isNot(second.uuid));

    await scenarioRepo.addSource(
      scenarioId: scenario.id,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: first.id,
      tagUuid: first.uuid,
    );
    await scenarioRepo.addSource(
      scenarioId: scenario.id,
      storageId: '',
      path: '',
      recursive: true,
      kind: ScenarioSourceKind.tagMembers,
      tagId: second.id,
      tagUuid: second.uuid,
    );

    var sources = await scenarioRepo.getSources(scenario.id);
    expect(
      sources.where((s) => s.sourceKind == ScenarioSourceKind.tagMembers).length,
      2,
    );
    expect(
      sources
          .where((s) => s.sourceKind == ScenarioSourceKind.tagMembers)
          .map((s) => s.tagUuid)
          .toSet(),
      {first.uuid, second.uuid},
    );

    await tagRepo.deleteTagCascade(first.id);
    sources = await scenarioRepo.getSources(scenario.id);
    expect(
      sources.where((s) => s.sourceKind == ScenarioSourceKind.tagMembers).length,
      1,
    );
    expect(sources.single.tagUuid, second.uuid);
  });

  test('adding a member bumps the monotic membership revision', () async {
    final tagRepo = DbModule.tagPlayRepo;
    final tag = await tagRepo.createTag(name: 'Revision');
    expect(await tagRepo.membershipRevisionOf(tag.id), 0);

    await tagRepo.addMember(
      tagId: tag.id,
      storageId: 's1',
      pathSegments: const ['a.mp4'],
    );
    final afterAdd = await tagRepo.membershipRevisionOf(tag.id);
    expect(afterAdd, greaterThan(0));

    await tagRepo.removeMember(
      tagId: tag.id,
      storageId: 's1',
      pathSegments: const ['a.mp4'],
    );
    expect(await tagRepo.membershipRevisionOf(tag.id), greaterThan(afterAdd));
  });
}

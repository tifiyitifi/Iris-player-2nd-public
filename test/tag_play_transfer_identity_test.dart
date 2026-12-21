import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/settings_transfer/engine/tag_play_coder.dart';
import 'package:iris/features/settings_transfer/model/import_resolution.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';

import 'helpers/sqlite3_loader.dart';

/// A tag's identity is its portable uuid. An appended import of an export
/// whose tags already exist locally must not create a SECOND row with the same
/// uuid: the scenario coder resolves tag sources by uuid, so a duplicate makes
/// that lookup ambiguous.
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
  });

  tearDownAll(() async {
    await db.close();
  });

  Map<String, dynamic> payloadWith({
    required String name,
    String? uuid,
    List<String> paths = const [],
  }) =>
      {
        'subVersion': 1,
        'payload': [
          {
            'tag': {
              'id': 0,
              'name': name,
              'description': '',
              'uuid': uuid,
              'membershipRevision': 0,
            },
            'members': [
              for (final p in paths) {'storageId': 's', 'path': p},
            ],
            'viewState': null,
          },
        ],
        'presets': [],
        'aux': {},
      };

  test('an overwrite import follows the uuid identity, not the name',
      () async {
    final repo = DbModule.tagPlayRepo;
    final nameHolder = await repo.createTag(name: 'OverwriteName');
    final identityHolder = await repo.createTag(name: 'OverwriteIdentity');

    final results = await TagPlayCoder().importSection(
      payloadWith(
        name: 'OverwriteName',
        uuid: identityHolder.uuid,
        paths: ['tag/a.mp4'],
      ),
      resolution: TransferResolution.overwrite,
      skipErrors: false,
    );
    expect(results.every((r) => r.ok), isTrue, reason: results.toString());

    final tags = await repo.tags();
    expect(tags.where((t) => t.uuid == identityHolder.uuid), hasLength(1),
        reason: 'one portable identity, one row');
    expect((await repo.tagById(nameHolder.id))!.uuid, nameHolder.uuid,
        reason: 'the other name holder keeps its own identity');
    final target = await repo.tagById(identityHolder.id);
    expect(target!.name, 'OverwriteName',
        reason: 'the exported definition lands on the identity row');
    expect((await repo.membersOf(identityHolder.id)).map((m) => m.path),
        contains('tag/a.mp4'));
  });

  test('an overwrite import without a uuid keeps the local identity',
      () async {
    final repo = DbModule.tagPlayRepo;
    final local = await repo.createTag(name: 'LegacyOverwrite');

    await TagPlayCoder().importSection(
      payloadWith(name: 'LegacyOverwrite'),
      resolution: TransferResolution.overwrite,
      skipErrors: false,
    );

    expect((await repo.tagById(local.id))!.uuid, local.uuid);
    expect(
      (await repo.tags()).where((t) => t.name == 'LegacyOverwrite'),
      hasLength(1),
    );
  });

  test('an appended import never duplicates a tag uuid', () async {
    final repo = DbModule.tagPlayRepo;
    final original = await repo.createTag(name: 'Favorites');
    expect(original.uuid, isNotNull);

    final payload = await TagPlayCoder().encode();
    expect(payload, isNotNull);
    final results = await TagPlayCoder().importSection(
      payload,
      resolution: TransferResolution.append,
      skipErrors: false,
    );
    expect(results.every((r) => r.ok), isTrue, reason: results.toString());

    final tags = await repo.tags();
    expect(
      tags.where((t) => t.uuid == original.uuid),
      hasLength(1),
      reason: 'one portable identity, one row',
    );
  });

  test('two entries of one uuid under overwrite land on one row', () async {
    final repo = DbModule.tagPlayRepo;
    final target = await repo.createTag(name: 'DupUuidSeed');

    final payload = {
      'subVersion': 1,
      'payload': [
        for (final (name, path) in [('DupUuidOne', 'dup/one.mp4'), ('DupUuidTwo', 'dup/two.mp4')])
          {
            'tag': {
              'id': 0,
              'name': name,
              'description': '',
              'uuid': target.uuid,
              'membershipRevision': 0,
            },
            'members': [
              {'storageId': 's', 'path': path},
            ],
            'viewState': null,
          },
      ],
      'presets': [],
      'aux': {},
    };

    final results = await TagPlayCoder().importSection(
      payload,
      resolution: TransferResolution.overwrite,
      skipErrors: false,
    );
    expect(results.every((r) => r.ok), isTrue, reason: results.toString());

    final tags = await repo.tags();
    expect(tags.where((t) => t.uuid == target.uuid), hasLength(1),
        reason: 'the second entry must resolve to the first row');
    final row = tags.firstWhere((t) => t.uuid == target.uuid);
    expect(row.name, 'DupUuidTwo',
        reason: 'the later definition wins on the same identity');
    expect((await repo.membersOf(row.id)).map((m) => m.path),
        containsAll(['dup/one.mp4', 'dup/two.mp4']));
  });

  test('a rename inside one payload refreshes the name index', () async {
    final repo = DbModule.tagPlayRepo;
    final original = await repo.createTag(name: 'LoopX');

    final payload = {
      'subVersion': 1,
      'payload': [
        {
          'tag': {
            'id': 0,
            'name': 'LoopY',
            'description': '',
            'uuid': original.uuid,
            'membershipRevision': 0,
          },
          'members': [],
          'viewState': null,
        },
        {
          // A pre-uuid entry: it may only match by NAME.
          'tag': {
            'id': 0,
            'name': 'LoopX',
            'description': '',
            'uuid': null,
            'membershipRevision': 0,
          },
          'members': [],
          'viewState': null,
        },
      ],
      'presets': [],
      'aux': {},
    };

    final results = await TagPlayCoder().importSection(
      payload,
      resolution: TransferResolution.overwrite,
      skipErrors: false,
    );
    expect(results.every((r) => r.ok), isTrue, reason: results.toString());

    final renamed = await repo.tagById(original.id);
    expect(renamed!.name, 'LoopY',
        reason: 'the stale name entry must not clobber the rename');
    expect((await repo.tags()).where((t) => t.name == 'LoopX'), hasLength(1),
        reason: 'the second entry creates its own row instead of reusing the renamed one');
  });
}

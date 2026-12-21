import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/browse/paged_scenario_browse_data_source.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';

/// A 副音 browse surface only uses browse to add rows - but a FILE row is a
/// play action, and it must land on the 副音 runtime instead of dying silently
/// in the foreground-only capability check (ADR 0034/0036).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    DbModule.init(db);
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
  });

  tearDownAll(() => db.close());

  testWidgets('a file row on a Sub Audio browse reaches the Sub Audio landing',
      (tester) async {
    final store = usePlaybackScenarioStore();
    final scenario = await store.createScenario('bg-browse');
    await store.addSourceFor(scenario.id,
        storageId: 's', path: 'a', recursive: true);
    await DbModule.mediaNodesDao.insertNode(MediaNode.file(
      id: 'f:s:a/x.mp4',
      storageId: 's',
      path: const ['a', 'x.mp4'],
      name: 'x.mp4',
      mediaType: MediaType.video,
    ));

    final ds = PagedScenarioBrowseDataSource(
      scenarioId: scenario.id,
      initialStorageId: 's',
      initialPath: 'a',
      target: ScenarioSurfaceTarget.background,
    );
    addTearDown(ds.dispose);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ds.handleItemTap(
              context,
              const ScenarioBrowseItem(
                kind: ScenarioBrowseItemKind.file,
                storageId: 's',
                path: 'a/x.mp4',
                name: 'x.mp4',
              ),
            ),
            child: const Text('tap'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('tap'));
    // The dialog is the proof that the tap reached playBgResolvedItem (the
    // empty 副音 queue refuses the file with an explanation, not silence).
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }

    expect(find.text('Not in the Sub Audio list'), findsOneWidget);
  });
}

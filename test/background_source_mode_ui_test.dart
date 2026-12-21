import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/model/enum/background_source_mode.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/sources/paged_scenario_sources_data_source.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';

/// The 副音 sources page: a synced source mode owns the rows (read-only list),
/// and the mode menu is the only edit entry (ADR 0033/0034).
void main() {
  setUpAll(() async {
    final db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
    usePlayQueueStore();
    await usePlayQueueStore().initialized;
    useAppStore();
    await useAppStore().initialized;
  });

  const item = ScenarioManageItem(
    kind: ScenarioManageItemKind.source,
    group: ScenarioManageGroup.dirSources,
    sourceId: 1,
    title: 'dir',
    subtitle: '',
    sortName: 'dir',
    containerKey: 's:/dir',
    storageName: 'S',
    storageId: 's',
    path: 'dir',
  );

  testWidgets('a synced 副音 source set is read-only and offers the mode menu',
      (tester) async {
    await tester.pump(const Duration(milliseconds: 100));
    final store = usePlaybackScenarioStore();
    final bg = await store.ensureBackgroundWorkspace();
    await store.setBackgroundSourceMode(
      bg.id,
      BackgroundSourceMode.tagAndForeground,
    );

    final ds = PagedScenarioSourcesDataSource(
      scenarioId: bg.id,
      embeddedInStoragesDb: true,
      target: ScenarioSurfaceTarget.background,
    );
    addTearDown(ds.dispose);
    await ds.load();

    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(builder: (context) {
        ctx = context;
        return const SizedBox();
      }),
    ));
    await tester.pumpAndSettle();

    // Read-only: no single-row removal, no bulk removal.
    expect(ds.getItemTrailingActions(ctx, item), isEmpty);
    final selection = ds.buildCustomSelectionActions(ctx);
    expect(
      selection.where((a) => a.label == 'Remove selected from scenario'),
      isEmpty,
    );

    final actions = ds.buildCustomPageActions(ctx);
    final menu = actions.firstWhere((a) => a.label == 'Source set');
    final modes = menu.subActions!;
    expect(
      modes.firstWhere((a) => a.label == 'Tag + foreground').checked,
      isTrue,
      reason: 'the menu mirrors the scenario row',
    );
    expect(modes.any((a) => a.label == 'Sync now'), isTrue);
    expect(modes.any((a) => a.label == 'Switch to custom'), isTrue);
    expect(
      actions.where((a) => a.label == 'Clean up redundant additions'),
      isEmpty,
      reason: 'deduping explicit includes edits the synced set',
    );

    // Switching to custom hands the rows back to the user.
    await store.setBackgroundSourceMode(bg.id, BackgroundSourceMode.custom);
    await ds.load();
    expect(ds.getItemTrailingActions(ctx, item), isNotEmpty);
    final customSelection = ds.buildCustomSelectionActions(ctx);
    expect(
      customSelection.where((a) => a.label == 'Remove selected from scenario'),
      isNotEmpty,
    );
    final customActions = ds.buildCustomPageActions(ctx);
    expect(
      customActions.where((a) => a.label == 'Clean up redundant additions'),
      isNotEmpty,
    );
  });

  testWidgets('loading a scenario overwrites 副音 and switches it to custom',
      (tester) async {
    await tester.pump(const Duration(milliseconds: 100));
    final store = usePlaybackScenarioStore();
    final sys = await store.ensureSystemPlayingScenario();
    await store.addSourceFor(
      sys.id,
      storageId: 's',
      path: 'fgdir',
      recursive: true,
    );
    final bg = await store.ensureBackgroundWorkspace();
    await store.setBackgroundSourceMode(
      bg.id,
      BackgroundSourceMode.tagAndForeground,
    );

    final ds = PagedScenarioSourcesDataSource(
      scenarioId: bg.id,
      embeddedInStoragesDb: true,
      target: ScenarioSurfaceTarget.background,
    );
    addTearDown(ds.dispose);
    await ds.load();

    late BuildContext ctx;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(builder: (context) {
        ctx = context;
        return const SizedBox();
      }),
    ));
    await tester.pumpAndSettle();

    Future<void> settle() async {
      for (var i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    final menu = ds
        .buildCustomPageActions(ctx)
        .firstWhere((a) => a.label == 'Source set');
    menu.subActions!
        .firstWhere((a) => a.label == 'Load scenario')
        .onPressed!();
    await settle();

    // Pick the foreground workspace by name, then confirm.
    await tester.tap(find.text(sys.name).last);
    await settle();
    await tester.tap(find.text('OK'));
    await settle();

    final loaded = await store.getScenario(bg.id);
    expect(loaded!.effectiveBackgroundSourceMode, BackgroundSourceMode.custom);
    final paths = (await store.getSources(bg.id)).map((s) => s.path);
    expect(paths, contains('fgdir'));
  });
}

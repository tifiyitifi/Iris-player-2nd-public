import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/media_library/model/media_lib/media_node.dart';
import 'package:iris/features/media_library/scan/store/recursive_scan_store.dart';
import 'package:iris/features/scenario_playback/actions/drag_drop_play_handler.dart';
import 'package:iris/features/scenario_playback/actions/scan_play_gate.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_source_kind.dart';
import 'package:iris/features/scenario_playback/playback/playback_provider_registry.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/db/storage_path_codec.dart';
import 'package:iris/models/db/storage_scope.dart';
import 'package:iris/models/storages/storage.dart';
import 'package:iris/models/storages/volume_identity.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:iris/store/warning_dialogs.dart';
import 'package:iris/utils/get_localizations.dart';
import 'package:iris/utils/path_conv.dart';
import 'package:path/path.dart' as p;

/// Regression suite for the desktop drop → scan-gate → playback leg.
///
/// A dropped folder that is not fully scanned is incremented on the spot: the
/// scan runs asynchronously, and the original play must survive it. Three real
/// defects shaped this contract:
///
/// 1. the resume was looked up in ONE global single-slot holder when a scan
///    settled, so a concurrent (or superseded) run settling first consumed or
///    cleared another action's intent — the drop that triggered the scan never
///    played, and only a second drop (folder now `scanDone`) worked;
/// 2. when the dropped root was already covered by a live scan but its DB stamp
///    had not landed yet, the gate offered 立即完整扫描 and then started nothing,
///    silently dropping the play;
/// 3. every newly-dropped path of an already-known storage opened the gate
///    dialog ("是否立即完整扫描？") plus the scan-options dialog, although that
///    scan only covers the dropped root — dropping different folders of one
///    storage therefore meant answering two dialogs each time.
///
/// The drop path now increments silently (no dialogs for a never-scanned root),
/// auto-plays when its OWN scan settles (no confirmation step), and awaits an
/// already-live run instead of discarding the play.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;
  late Directory tempRoot;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    DbModule.init(db);
    PlaybackProviderRegistry.init();
    // Wire the production path/storage-scope resolvers the gateway relies on.
    StorageScope.resolver =
        (id) => useStorageStore().findById(id)?.dataScopeId ?? id;
    StoragePathCodec.baseResolver =
        (id) => useStorageStore().findById(id)?.basePath;
    // Hermetic volume identity (no drive enumeration in tests).
    VolumeIdentity.debugResolver = (_) async => 'test-volume';

    useAppStore();
    await useAppStore().initialized;
    useStorageStore();
    await useStorageStore().initialized;
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
    useRecursiveScanStore();
    await useRecursiveScanStore().initialized;
    await runZonedGuarded(() async {
      usePlayQueueStore();
      await usePlayQueueStore().initialized;
    }, (e, st) {});
  });

  tearDownAll(() => db.close());

  setUp(() async {
    debugScanRunner = null;
    tempRoot = Directory.systemTemp.createTempSync('iris_drop_gate_');
    final store = usePlaybackScenarioStore();
    final sys = await store.ensureSystemPlayingScenario();
    await store.refreshScenarios();
    await store.setActiveScenario(sys.id);
    await store.clearSources(sys.id);
    await store.clearExplicitItems(sys.id);
    await store.clearTemporaryExcludes(sys.id);
    await useAppStore().resetSuppressedWarnings();
    // These two prompts are unrelated to the flow under test; keeping them out
    // of the way makes the "no confirmation for a drop" assertion meaningful.
    await useAppStore().suppressWarning(kWarningScenarioWorkspace);
    await useAppStore().suppressWarning(kWarningDragDropScopeRestricted);
    await useRecursiveScanStore().resetScan();
  });

  tearDown(() {
    debugScanRunner = null;
    if (tempRoot.existsSync()) {
      tempRoot.deleteSync(recursive: true);
    }
  });

  var storageSeq = 0;

  /// Runs a drop through the real handler.
  ///
  /// `testWidgets` runs in a fake-async zone where real `dart:io` async (the
  /// handler's `FileStat.stat`) never completes; reading the stat synchronously
  /// keeps the production path identical while staying deterministic.
  Future<void> dropPaths(
    BuildContext context,
    List<String> paths,
    DragDropZone zone,
  ) {
    return IOOverrides.runZoned(
      () => DragDropPlayHandler.handle(context, paths, zone: zone),
      stat: (path) => Future<FileStat>.value(FileStat.statSync(path)),
    );
  }

  Future<Storage> addStorageFor(Directory root) async {
    final storage = Storage.local(
      id: 'drop-gate-test-${storageSeq++}',
      type: StorageType.internal,
      name: 'Temp',
      basePath: pathConv(root.path),
    );
    await useStorageStore().addStorage(storage);
    return storage;
  }

  Future<void> seedVideo(Storage storage, Directory dir, String name) async {
    final file = File(p.join(dir.path, name))..createSync();
    final segments = pathConv(file.path);
    await DbModule.mediaNodesDao.insertNode(MediaNode.file(
      id: 'seed:${storage.id}:${segments.join('/')}',
      storageId: storage.id,
      path: segments,
      name: name,
      mediaType: MediaType.video,
    ));
  }

  /// Drains async DB/scene work after a tap (same shape as the scenario tests).
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Mounts a host with one button per [actions] entry and captures the
  /// localized gate/scan labels so the test never hardcodes user-facing text.
  Future<Map<String, String>> pumpHost(
    WidgetTester tester,
    Map<String, Future<void> Function(BuildContext)> actions,
  ) async {
    final labels = <String, String>{};
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Builder(builder: (context) {
        final t = getLocalizations(context);
        labels['scanNow'] = t.gate_scan_now;
        labels['scanStart'] = t.scan_start;
        labels['appendedTitle'] = t.dlg_appended_title;
        labels['appendedNewItems'] = t.dlg_appended_new_items;
        labels['appendedNoneNew'] = t.dlg_appended_none_new;
        labels['ok'] = t.ok;
        return Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final entry in actions.entries)
                  TextButton(
                    onPressed: () => unawaited(entry.value(context)),
                    child: Text(entry.key),
                  ),
              ],
            ),
          ),
        );
      }),
    ));
    // Deferred l10n delegates load asynchronously.
    await tester.pumpAndSettle();
    return labels;
  }

  testWidgets(
      'an unscanned drop increments silently and plays once the scan settles',
      (tester) async {
    final dropDir = Directory(p.join(tempRoot.path, 'dropA'))..createSync();
    final storage = await addStorageFor(tempRoot);
    await seedVideo(storage, dropDir, 'a.mp4');
    await seedVideo(storage, dropDir, 'b.mp4');

    // Fake scan: flip the shared store through its real lifecycle so the gate's
    // settle anchor is exercised, without walking the filesystem.
    var scans = 0;
    debugScanRunner = (service, roots, context) async {
      scans++;
      final scanStore = useRecursiveScanStore();
      await scanStore.startScan(
        storageId: storage.id,
        depthPaths: {0: roots},
      );
      await scanStore.completeScan();
    };

    final labels = await pumpHost(tester, {
      'drop': (context) =>
          dropPaths(context, [dropDir.path], DragDropZone.override),
    });

    await tester.tap(find.text('drop'));
    await settle(tester);

    // A folder that was merely never indexed is not a decision: the drop is the
    // play request and the scan covers exactly that root, so it increments
    // without the gate dialog OR the scan-options dialog.
    expect(find.text(labels['scanNow']!), findsNothing);
    expect(find.text(labels['scanStart']!), findsNothing);
    expect(scans, 1,
        reason: 'the silent increment must still scan the dropped root');

    final current = await usePlaybackScenarioStore().getCurrentItem();
    expect(current, isNotNull,
        reason: 'the drop must resume into playback after its scan settles');
    expect(current!.media.path.join('/'), contains('dropA/a.mp4'));
    // A drop is an explicit play request: no confirmation step may stand
    // between the finished scan and playback.
  });

  testWidgets(
      'a drop covered by an already-live scan resumes when that run settles',
      (tester) async {
    final dropDir = Directory(p.join(tempRoot.path, 'dropB'))..createSync();
    final storage = await addStorageFor(tempRoot);
    await seedVideo(storage, dropDir, 'a.mp4');

    // A run is already scanning this exact root, but the DB stamp has not landed
    // yet (the gate therefore reports "unscanned").
    final scanStore = useRecursiveScanStore();
    final rootPath = '${storage.basePath.join('/')}/dropB';
    await scanStore.startScan(storageId: storage.id, depthPaths: {
      0: [rootPath],
    });

    var runnerCalls = 0;
    debugScanRunner = (service, roots, context) async => runnerCalls++;

    final labels = await pumpHost(tester, {
      'drop': (context) =>
          dropPaths(context, [dropDir.path], DragDropZone.override),
    });

    await tester.tap(find.text('drop'));
    await settle(tester);
    // Nothing new is started (the live run already covers the root), and no
    // dialog stands in the way of the silent increment.
    expect(find.text(labels['scanNow']!), findsNothing);
    expect(find.text(labels['scanStart']!), findsNothing);
    expect(runnerCalls, 0,
        reason: 'a covering live run must not be duplicated');
    expect(await usePlaybackScenarioStore().getCurrentItem(), isNull,
        reason: 'playback waits for the live run to settle');

    // The live run finishes: the drop must resume instead of being swallowed.
    await scanStore.completeScan();
    await settle(tester);

    final current = await usePlaybackScenarioStore().getCurrentItem();
    expect(current, isNotNull,
        reason: 'a live covering scan must not drop the pending play');
    expect(current!.media.path.join('/'), contains('dropB/a.mp4'));
  });

  testWidgets(
      'one action settling first cannot consume another action\'s pending play',
      (tester) async {
    final storage = await addStorageFor(tempRoot);
    final settleA = Completer<void>();
    final settleB = Completer<void>();
    debugScanRunner = (service, roots, context) async {
      final root = roots.single;
      if (root.endsWith('/gateA')) {
        await settleA.future;
      } else {
        await settleB.future;
      }
    };

    var resumedA = 0;
    var resumedB = 0;

    ScenarioSourceSpec specFor(String name) => (
          storageId: storage.id,
          path: '${storage.basePath.join('/')}/$name',
          recursive: true,
          kind: ScenarioSourceKind.folder,
        );

    final labels = await pumpHost(tester, {
      'actionA': (context) => ensureDirsScannedWithAutoPlay(
            context,
            [specFor('gateA')],
            playOnScanNow: () async => resumedA++,
          ),
      'actionB': (context) => ensureDirsScannedWithAutoPlay(
            context,
            [specFor('gateB')],
            playOnScanNow: () async => resumedB++,
          ),
    });

    // Both actions increment silently: two scans are now in flight, each with
    // its own settle anchor.
    await tester.tap(find.text('actionA'));
    await settle(tester);
    await tester.tap(find.text('actionB'));
    await settle(tester);
    expect(find.text(labels['scanNow']!), findsNothing);
    expect(find.text(labels['scanStart']!), findsNothing);
    expect(resumedA, 0);
    expect(resumedB, 0);

    // A's scan settles first. It must resume A only — B's intent lives in B's
    // own closure, not in a shared slot A could read (the old global holder).
    settleA.complete();
    await settle(tester);
    expect(resumedA, 1, reason: 'A resumes when its own scan settles');
    expect(resumedB, 0, reason: 'A must never resume B');

    settleB.complete();
    await settle(tester);
    expect(resumedB, 1,
        reason: 'B must still resume after A settled first (no cross-talk)');
  });

  testWidgets(
      'one action waits for every root of its batch, not just the first',
      (tester) async {
    final storage = await addStorageFor(tempRoot);
    // Sibling folders: `collapseGateDirs` cannot merge them, so this action
    // starts two chained runs.
    for (final name in ['multiA', 'multiB']) {
      Directory(p.join(tempRoot.path, name)).createSync();
    }

    final gateA = Completer<void>();
    final gateB = Completer<void>();
    final started = <String>[];
    debugScanRunner = (service, roots, context) async {
      final root = roots.single;
      started.add(root);
      final scanStore = useRecursiveScanStore();
      await scanStore.startScan(
        storageId: storage.id,
        depthPaths: {0: roots},
      );
      // Production fires this right after registering the run; it is what
      // anchors the resume to THIS root's playable point.
      service.onScanStarted?.call();
      if (root.endsWith('/multiA')) {
        await gateA.future;
      } else {
        await gateB.future;
      }
      await scanStore.completeScan();
    };

    var resumed = 0;
    ScenarioSourceSpec specFor(String name) => (
          storageId: storage.id,
          path: '${storage.basePath.join('/')}/$name',
          recursive: true,
          kind: ScenarioSourceKind.folder,
        );

    await pumpHost(tester, {
      'action': (context) => ensureDirsScannedWithAutoPlay(
            context,
            [specFor('multiA'), specFor('multiB')],
            playOnScanNow: () async => resumed++,
          ),
    });

    await tester.tap(find.text('action'));
    await settle(tester);
    // The batch is chained: only the first root is scanning so far.
    expect(started, [endsWith('/multiA')]);
    expect(resumed, 0);

    // The FIRST root reaching its playable point must not resume: the queue
    // would be built from that folder alone (and an empty first folder used to
    // report "no playable content" even though the second one had files).
    gateA.complete();
    await settle(tester);
    expect(started, hasLength(2),
        reason: 'the chained batch must go on to the second root');
    expect(resumed, 0,
        reason: 'resuming on the first root plays a partial queue');

    gateB.complete();
    await settle(tester);
    expect(resumed, 1,
        reason: 'the action resumes once EVERY root is playable');
  });

  testWidgets(
      'an append-band drop reports the queue change and a repeat no-op',
      (tester) async {
    // The reported "adding does nothing": an append used to be completely
    // silent, so a landing batch (and a repeat drop the unique row key already
    // covered) both looked like a no-op.
    final file = File(p.join(tempRoot.path, 'a.mp4'))..createSync();
    await addStorageFor(tempRoot);

    final labels = await pumpHost(tester, {
      'drop': (context) =>
          dropPaths(context, [file.path], DragDropZone.appendHead),
    });

    await tester.tap(find.text('drop'));
    await settle(tester);

    expect(find.text(labels['appendedTitle']!), findsOneWidget,
        reason: 'an append must confirm that it landed');
    expect(find.text(labels['appendedNewItems']!), findsOneWidget);
    final t = getLocalizations(tester.element(find.byType(Scaffold).first));
    expect(find.text(t.dlg_appended_after(1, 1)), findsOneWidget,
        reason: 'the counter must show the appended item');

    final store = usePlaybackScenarioStore();
    final sys = await store.ensureSystemPlayingScenario();
    expect(await DbModule.scenarioRepo.getExplicitItems(sys.id), hasLength(1));

    // Dismiss, then repeat the SAME drop: the UNIQUE(scenario,storage,path) row
    // is an upsert no-op, so the count cannot move — the dialog has to say why.
    await tester.tap(find.text(labels['ok']!));
    await tester.pumpAndSettle();
    await tester.tap(find.text('drop'));
    await settle(tester);

    expect(find.text(labels['appendedTitle']!), findsOneWidget);
    expect(find.text(labels['appendedNoneNew']!), findsOneWidget,
        reason: 'a repeat append must not look like a silent failure');
    expect(find.text(labels['appendedNewItems']!), findsNothing,
        reason: 'nothing new was added, so no item may be listed as new');
    expect(await DbModule.scenarioRepo.getExplicitItems(sys.id), hasLength(1),
        reason: 'the repeat must not duplicate the explicit row');
  });
}

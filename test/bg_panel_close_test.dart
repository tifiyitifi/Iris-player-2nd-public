import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/app_identity/store/use_app_identity_store.dart';
import 'package:iris/features/background_playback/engine/background_playback_engine.dart';
import 'package:iris/features/background_playback/engine/background_playback_scope.dart';
import 'package:iris/features/background_playback/store/use_background_playback_store.dart';
import 'package:iris/features/background_playback/view/background_queue_panel.dart';
import 'package:iris/features/scenario_playback/actions/scenario_playback_common.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/file.dart';
import 'package:iris/models/store/app_state.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/store/use_storage_store.dart';
import 'package:provider/provider.dart';
import 'package:zustand/zustand.dart';

import 'helpers/sqlite3_loader.dart';

/// C3 acceptance: closing the 副音 queue panel is a pure surface unmount; the
/// background engine keeps playing the same file.
class _PlayingProbeEngine extends BackgroundPlaybackEngine {
  _PlayingProbeEngine()
      : super(backend: PlayerBackend.mediaKit, attachNative: false);

  int opens = 0;
  int pauses = 0;

  @override
  Future<void> open(FileItem next, {required bool autoplay}) async {
    opens++;
    file = next;
    isInitializing = false;
    isPlaying = autoplay;
    notifyListeners();
  }

  @override
  Future<void> play() async {
    isPlaying = true;
    completionPending = false;
    notifyListeners();
  }

  @override
  Future<void> pause() async {
    pauses++;
    isPlaying = false;
    notifyListeners();
  }

  @override
  Future<void> stop() async {
    file = null;
    isPlaying = false;
    isInitializing = false;
    notifyListeners();
  }
}

class _PanelHost extends StatelessWidget {
  const _PanelHost({required this.showPanel});

  final bool showPanel;

  @override
  Widget build(BuildContext context) =>
      showPanel ? const BackgroundQueuePanel() : const SizedBox.shrink();
}

FileItem _file(String name) => FileItem(
      storageId: 's1',
      name: name,
      uri: 'file:///Anime/$name',
      path: ['Anime', name],
    );

Widget _harness({
  required BackgroundPlaybackEngine engine,
  required bool showPanel,
}) =>
    InheritedProvider<StoreLocator>.value(
      value: StoreLocator(),
      startListening: (InheritedContext<StoreLocator?> e, StoreLocator value) {
        final sub = value.changes.listen((_) => e.markNeedsNotifyDependents());
        return sub.cancel;
      },
      lazy: false,
      child: MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: BackgroundPlaybackScope(
          debugEngine: engine,
          child: _PanelHost(showPanel: showPanel),
        ),
      ),
    );

void main() {
  ensureSqlite3Loaded();
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  late AppDatabase db;
  late _PlayingProbeEngine engine;

  setUpAll(() async {
    db = AppDatabase(NativeDatabase.memory());
    await DbModule.init(db);
    await DbModule.scenarioRepo.ensureSystemPlayingScenario();
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
    await usePlaybackScenarioStore().ensureReady();
    usePlayQueueStore();
    await usePlayQueueStore().initialized;
    useAppStore();
    await useAppStore().initialized;
    useStorageStore();
    await useStorageStore().initialized;
    useAppIdentityStore();
  });

  tearDownAll(() => db.close());

  setUp(() async {
    final app = useAppStore();
    app.set(app.state.copyWith(
      useMetadataSettings: true,
      useLegacyStoragePersistence: false,
      useScenarioDrivenPlayback: true,
    ));
    await useBackgroundPlaybackStore().initialized;
    await ensureBackgroundPlaybackWorkspace();
    engine = _PlayingProbeEngine();
  });

  tearDown(() {
    engine.dispose();
  });

  testWidgets('closing the Sub Audio queue panel keeps the engine playing',
      (tester) async {
    final bg = useBackgroundPlaybackStore();
    final file = _file('a.mp4');
    bg.set(bg.state.copyWith(
      enabled: true,
      gateOpen: true,
      bgAutoPlay: true,
      bgOutOfScope: false,
      bgExhausted: false,
      bgQueueEnded: false,
      queue: [file],
      queueWindowStart: 0,
      queueTotal: 1,
      currentIndex: 0,
    ));

    await tester.pumpWidget(_harness(engine: engine, showPanel: true));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }
    expect(engine.opens, 1, reason: 'the runtime opened the queue file');
    expect(engine.isPlaying, isTrue);

    // Close the panel: only the panel subtree unmounts.
    await tester.pumpWidget(_harness(engine: engine, showPanel: false));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 30));
    }

    expect(engine.pauses, 0, reason: 'closing the panel must not pause');
    expect(engine.isPlaying, isTrue,
        reason: 'the background engine keeps playing after the panel closes');
    expect(engine.file?.name, 'a.mp4');
    expect(bg.state.enabled, isTrue);
    expect(bg.state.gateOpen, isTrue);
    expect(bg.state.currentIndex, 0);
  });
}

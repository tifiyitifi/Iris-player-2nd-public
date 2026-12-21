import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/scenario_playback/actions/scenario_surface_targets.dart';
import 'package:iris/features/scenario_playback/model/domain/scenario.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_kind.dart';
import 'package:iris/features/scenario_playback/model/enum/scenario_surface_target.dart';
import 'package:iris/features/scenario_playback/store/use_playback_scenario_store.dart';
import 'package:iris/features/scenario_playback/view/coordinator/scenario_browser.dart';
import 'package:iris/features/scenario_playback/view/coordinator/scenario_browser_store.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_play_queue_store.dart';
import 'package:iris/widgets/popup.dart';

/// SURF-1: a scenario surface addresses a TARGET (foreground / 副音), never the
/// global active scenario. The 副音 panel must be able to open the same manager
/// pages without hijacking the foreground runtime, and the two mounted
/// browsers must not share their temporary page slots.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  setUpAll(() async {
    await DbModule.init(AppDatabase(NativeDatabase.memory()));
    usePlaybackScenarioStore();
    await usePlaybackScenarioStore().initialized;
    await runZonedGuarded(() async {
      usePlayQueueStore();
      await usePlayQueueStore().initialized;
      useAppStore();
      await useAppStore().initialized;
    }, (Object e, StackTrace st) {});
  });

  setUp(() {
    final scenarios = usePlaybackScenarioStore();
    scenarios.set(scenarios.state.copyWith(
      activeScenarioId: 'fg-1',
      scenarios: const [
        Scenario(id: 'fg-1', name: 'FG'),
        Scenario(id: 'bg-1', name: 'BG', type: ScenarioKind.background),
      ],
    ));
    final browser = useScenarioBrowserStore();
    browser
      ..resetQueueOverride()
      ..resetQueueOverride(ScenarioSurfaceTarget.background)
      ..setMode(ScenarioBrowserMode.queue);
  });

  test('each target resolves its own scenario', () {
    expect(resolveScenarioSurfaceId(ScenarioSurfaceTarget.foreground),
        'fg-1');
    expect(
        resolveScenarioSurfaceId(ScenarioSurfaceTarget.background), 'bg-1');
  });

  test('the two targets never share a temporary page slot', () {
    final browser = useScenarioBrowserStore()
      ..setQueueOverrideMode(ScenarioBrowserMode.queue)
      ..setQueueOverrideMode(
          ScenarioBrowserMode.sources, ScenarioSurfaceTarget.background);

    expect(browser.queueOverrideMode(), ScenarioBrowserMode.queue);
    expect(
        browser.queueOverrideMode(ScenarioSurfaceTarget.background),
        ScenarioBrowserMode.sources);

    browser.resetQueueOverride(ScenarioSurfaceTarget.background);
    expect(browser.queueOverrideMode(), ScenarioBrowserMode.queue,
        reason: 'resetting one target must not clear the other');
    expect(browser.queueOverrideMode(ScenarioSurfaceTarget.background), isNull);
  });

  test('managing the 副音 panel never writes the foreground active scenario',
      () async {
    await openManagerFromQueue(
      _NoopBuildContext(),
      scenarioId: 'bg-1',
      direction: PopupDirection.right,
      target: ScenarioSurfaceTarget.background,
    );

    expect(usePlaybackScenarioStore().state.activeScenarioId, 'fg-1',
        reason: 'a 副音 manager is not a foreground navigation');
    final browser = useScenarioBrowserStore();
    expect(browser.queueOverrideMode(ScenarioSurfaceTarget.background),
        ScenarioBrowserMode.sources);
    expect(browser.queueOverrideMode(), isNull,
        reason: 'the foreground slot stays free');
  });

  test('managing the foreground queue still aligns the active scenario',
      () async {
    await openManagerFromQueue(
      _NoopBuildContext(),
      scenarioId: 'fg-1',
      direction: PopupDirection.right,
    );

    expect(usePlaybackScenarioStore().state.activeScenarioId, 'fg-1');
    expect(useScenarioBrowserStore().queueOverrideMode(),
        ScenarioBrowserMode.sources);
  });
}

/// [openManagerFromQueue] only reads `mounted` from the context in this path.
class _NoopBuildContext implements BuildContext {
  @override
  bool get mounted => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}




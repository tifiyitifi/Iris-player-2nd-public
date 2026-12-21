import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/l10n/app_localizations.dart';
import 'package:iris/models/db/app_database.dart';
import 'package:iris/models/db/db_module.dart';
import 'package:iris/models/store/gesture/gesture_region_layout.dart';
import 'package:iris/models/store/gesture_region.dart';
import 'package:iris/pages/player/overlays/gesture_tips_overlay.dart';
import 'package:iris/features/tag_play/store/use_tag_play_store.dart';
import 'package:iris/store/use_app_store.dart';
import 'package:iris/store/use_player_ui_store.dart';
import 'package:provider/provider.dart';
import 'package:zustand/zustand.dart';

Widget _providerScope(Widget child) {
  return InheritedProvider<StoreLocator>.value(
    value: StoreLocator(),
    startListening: (InheritedContext<StoreLocator?> e, StoreLocator value) {
      final sub = value.changes.listen((_) => e.markNeedsNotifyDependents());
      return sub.cancel;
    },
    lazy: false,
    child: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const secureStorageChannel =
      MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(secureStorageChannel, (call) async => null);

  setUpAll(() async {
    await DbModule.init(AppDatabase(NativeDatabase.memory()));
    useAppStore();
    await useAppStore().initialized;
    usePlayerUiStore();
    useTagPlayStore();
  });

  tearDown(() {
    usePlayerUiStore().updateIsShowGestureTips(false);
    usePlayerUiStore().updateGestureGuidePage(0);
    useTagPlayStore().set(useTagPlayStore().state.copyWith(
          activeViewTagId: null,
          viewStackTagIds: const [],
        ));
  });

  Future<void> pumpGuide(WidgetTester tester) async {
    usePlayerUiStore().updateIsShowGestureTips(true);
    await tester.pumpWidget(_providerScope(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: GestureTipsOverlay(key: UniqueKey())),
    )));
    await tester.pumpAndSettle();
  }

  testWidgets('a guard-enabled double-tap region shows its lock window',
      (tester) async {
    final app = useAppStore();
    final previous = app.state.gestureLayoutProfiles;
    addTearDown(() {
      app.set(app.state.copyWith(gestureLayoutProfiles: previous));
    });

    final base = defaultGestureLayoutProfiles[kLayoutRegionPortrait]!;
    final doubleTap = base[GestureIntent.doubleTap]!;
    final index = doubleTap.regions.indexWhere(
      (r) => r.action.type == GestureActionType.seekForward,
    );
    final regions = [
      for (var i = 0; i < doubleTap.regions.length; i++)
        doubleTap.regions[i].copyWith(
          suppressSingleTapAfterDoubleTap: i == index,
          suppressSingleTapSeconds: kDefaultTapGuardSeconds,
        ),
    ];

    app.set(app.state.copyWith(
      useMetadataSettings: true,
      gestureLayoutProfiles: {
        ...previous,
        kLayoutRegionPortrait: {
          ...base,
          GestureIntent.doubleTap: doubleTap.copyWith(regions: regions),
        },
      },
    ));

    await pumpGuide(tester);

    expect(find.textContaining('双击后 10 秒内单击无效'), findsOneWidget);
  });

  testWidgets('a double-tap region without the guard shows no lock note',
      (tester) async {
    final app = useAppStore();
    final previous = app.state.gestureLayoutProfiles;
    addTearDown(() {
      app.set(app.state.copyWith(gestureLayoutProfiles: previous));
    });

    // The shipped defaults arm seek cells, so this case must explicitly turn
    // every guard off before asserting silence.
    final base = defaultGestureLayoutProfiles[kLayoutRegionPortrait]!;
    final doubleTap = base[GestureIntent.doubleTap]!;
    final regions = [
      for (final r in doubleTap.regions)
        r.copyWith(
          suppressSingleTapAfterDoubleTap: false,
          suppressSingleTapSeconds: kDefaultTapGuardSeconds,
        ),
    ];

    app.set(app.state.copyWith(
      useMetadataSettings: true,
      gestureLayoutProfiles: {
        ...previous,
        kLayoutRegionPortrait: {
          ...base,
          GestureIntent.doubleTap: doubleTap.copyWith(regions: regions),
        },
      },
    ));

    await pumpGuide(tester);

    expect(find.textContaining('内单击无效'), findsNothing);
  });
}

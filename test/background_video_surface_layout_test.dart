import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris/features/background_playback/engine/background_playback_engine.dart';
import 'package:iris/features/background_playback/view/background_video_surface.dart';
import 'package:iris/models/store/app_state.dart' show PlayerBackend;
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late BackgroundPlaybackEngine engine;

  setUp(() {
    engine = BackgroundPlaybackEngine(
      backend: PlayerBackend.mediaKit,
      attachNative: false,
    );
  });
  tearDown(() => engine.dispose());

  Widget harness(Widget surface) =>
      ChangeNotifierProvider<BackgroundPlaybackEngine>.value(
        value: engine,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 400,
              height: 300,
              child: Stack(children: [surface]),
            ),
          ),
        ),
      );

  testWidgets('a null rect keeps the surface hidden but positioned',
      (tester) async {
    await tester.pumpWidget(harness(const BackgroundPlaybackVideoSurface()));
    expect(find.byKey(const ValueKey('background_video_surface_empty')),
        findsOneWidget);
    // The Stack contract: the hidden surface still fills its parent.
    expect(
      tester.getRect(
          find.byKey(const ValueKey('background_video_surface_empty'))),
      const Rect.fromLTWH(0, 0, 400, 300),
    );
  });

  testWidgets('the pip / split rect positions the 副音 picture', (tester) async {
    await tester.pumpWidget(harness(
      const BackgroundPlaybackVideoSurface(
        rect: Rect.fromLTWH(250, 180, 120, 90),
      ),
    ));
    expect(
      tester.getRect(
          find.byKey(const ValueKey('background_video_surface_empty'))),
      const Rect.fromLTWH(250, 180, 120, 90),
    );
  });

  testWidgets('an empty Sub Audio pane never paints the black plate',
      (tester) async {
    // pip overlays the foreground picture, so a plate with nothing behind it
    // would punch a black hole into the video for the whole open/track-switch
    // window. The plate exists only under a real picture (ADR 0035: the
    // degradation always leaves one visible picture).
    await tester.pumpWidget(harness(
      const BackgroundPlaybackVideoSurface(
        rect: Rect.fromLTWH(0, 0, 100, 100),
        backdrop: true,
      ),
    ));
    expect(find.byType(ColoredBox), findsNothing);
    expect(find.byKey(const ValueKey('background_video_surface_empty')),
        findsOneWidget);
  });

  testWidgets('fullscreen keeps no backdrop', (tester) async {
    await tester.pumpWidget(harness(
      const BackgroundPlaybackVideoSurface(
        rect: Rect.fromLTWH(0, 0, 400, 300),
      ),
    ));
    expect(find.byType(ColoredBox), findsNothing);
  });
}
